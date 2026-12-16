import UIKit
import StoreKit
import SwiftUI
import Observation
import RevenueCat
import RevenueCatUI
import os

private let proLog = Logger(subsystem: "com.carspot.andrea.app", category: "pro")

/// Pro con RevenueCat. Il paywall è nativo (`ProPaywallView`); l'acquisto passa da RevenueCat
/// quando c'è la chiave (ricavi, webhook verso Supabase), altrimenti direttamente da StoreKit
/// (prove in Xcode con `Config/CarSpot.storekit`). Pro = entitlement `car_spot_pro` di RevenueCat oppure un
/// abbonamento StoreKit attivo: vale anche offline e con il file di prova.
@MainActor @Observable
final class StorePro: ProService {
    private(set) var isPro = false
    @ObservationIgnored private var started = false
    @ObservationIgnored private var updates: Task<Void, Never>?
    @ObservationIgnored private weak var paywall: UIViewController?
    /// Il paywall d'apertura una volta per avvio, anche se il guscio ricompare.
    @ObservationIgnored private var launchPaywallShown = false
    /// Utente da collegare: arriva da `RootGate` anche prima di `start()` (che configura l'SDK).
    @ObservationIgnored private var userId: String?
    @ObservationIgnored private var identifiedUserId: String?
    @ObservationIgnored private var revenueCatPro = false

    private var usesRevenueCat: Bool { AppConfig.isRevenueCatConfigured }

    func start() async {
        guard !started else { return }
        started = true
        if usesRevenueCat {
            Purchases.configure(withAPIKey: AppConfig.revenueCatAPIKey)
            await applyIdentity()
            updates = Task { [weak self] in
                for await info in Purchases.shared.customerInfoStream {
                    self?.revenueCatPro = info.entitlements[AppConfig.proEntitlement]?.isActive == true
                    await self?.refresh()
                }
            }
        } else {
            // Senza RevenueCat le transazioni le chiudiamo noi.
            updates = Task { [weak self] in
                for await result in Transaction.updates {
                    if case .verified(let transaction) = result { await transaction.finish() }
                    await self?.refresh()
                }
            }
        }
        await refresh()
    }

    /// Pro da RevenueCat o da un abbonamento StoreKit attivo e verificato.
    func refresh() async {
        #if DEBUG
        if UserDefaults.standard.bool(forKey: "pro") { isPro = true; return }
        #endif
        var active = revenueCatPro
        for await result in Transaction.currentEntitlements where !active {
            if case .verified(let transaction) = result, AppConfig.proProductIDs.contains(transaction.productID),
               transaction.revocationDate == nil {
                active = true
            }
        }
        isPro = active
    }

    func identify(userId: String?) {
        self.userId = userId
        guard started else { return }
        Task { await applyIdentity() }
    }

    /// Solo l'id Clerk ("user_…"): arriva al webhook come `app_user_id`. Mai email o nome.
    private func applyIdentity() async {
        guard usesRevenueCat, userId != identifiedUserId else { return }
        let target = userId
        identifiedUserId = target
        do {
            if let target {
                let (info, _) = try await Purchases.shared.logIn(target)
                revenueCatPro = info.entitlements[AppConfig.proEntitlement]?.isActive == true
            } else if !Purchases.shared.isAnonymous {
                _ = try await Purchases.shared.logOut()
                revenueCatPro = false
            }
        } catch {
            proLog.error("RevenueCat login/logout: \(error.localizedDescription, privacy: .public)")
        }
        await refresh()
    }

    func presentPaywall(source: String) {
        guard !isPro, paywall == nil, Self.topController() != nil else { return }
        if source == "launch" {
            guard !launchPaywallShown else { return }
            launchPaywallShown = true
        }
        Task { await showPaywall(source: source) }
    }

    /// Paywall di RevenueCat (si modifica dal pannello, A/B test) se l'offering ne ha uno;
    /// altrimenti, o senza rete, il nostro `ProPaywallView`.
    private func showPaywall(source: String) async {
        // Placement = da dove si apre ("launch", "capture_limit"…): dal pannello (Targeting) ogni
        // punto può avere la sua offerta; senza regole vale l'offering corrente.
        let offerings = usesRevenueCat ? try? await Purchases.shared.offerings() : nil
        let offering = offerings?.currentOffering(forPlacement: source) ?? offerings?.current
        guard let top = Self.topController(), paywall == nil else { return }
        let close: () -> Void = { [weak self] in self?.paywall?.dismiss(animated: true) }
        let content: AnyView
        if let offering, offering.hasPaywall {
            content = AnyView(
                PaywallView(offering: offering, displayCloseButton: true)
                    .onPurchaseCompleted { [weak self] info in
                        self?.revenueCatPro = info.entitlements[AppConfig.proEntitlement]?.isActive == true
                        AppServices.analytics.track(.purchaseResult(product: "rc_paywall", result: "purchased"))
                        Task { await self?.refresh() }
                    }
                    .onRestoreCompleted { [weak self] info in
                        self?.revenueCatPro = info.entitlements[AppConfig.proEntitlement]?.isActive == true
                        Task { await self?.refresh() }
                    }
                    .onRequestedDismissal(close)
                    .onDisappear { [weak self] in
                        AppServices.analytics.track(.paywallClosed(source: source, purchased: self?.isPro == true))
                    }
            )
        } else {
            content = AnyView(ProPaywallView(source: source, store: self, onClose: close))
        }
        let host = UIHostingController(rootView: content.tint(CSColor.accent))
        host.modalPresentationStyle = .pageSheet
        host.overrideUserInterfaceStyle = top.traitCollection.userInterfaceStyle
        paywall = host
        top.present(host, animated: true)
        AppServices.analytics.track(.paywallShown(source: source))
    }

    // MARK: - Acquisto

    /// Piani da mostrare, annuale prima. Con RevenueCat: i pacchetti dell'offering corrente
    /// (Test Store in Debug); senza: i prodotti StoreKit di `AppConfig.proProductIDs`.
    func plans() async -> [StoreProduct] {
        var products: [StoreProduct] = []
        do {
            if usesRevenueCat {
                products = try await Purchases.shared.offerings().current?.availablePackages.map(\.storeProduct) ?? []
            } else {
                products = try await StoreKit.Product.products(for: AppConfig.proProductIDs)
                    .map { StoreProduct(sk2Product: $0) }
            }
        } catch {
            proLog.error("Piani Pro non caricati: \(error.localizedDescription, privacy: .public)")
        }
        return products.sorted { lhs, _ in lhs.subscriptionPeriod?.unit == .year }
    }

    /// Prova gratuita del piano, solo se l'utente ha ancora diritto (una per gruppo di abbonamenti).
    func freeTrial(of product: StoreProduct) async -> RevenueCat.SubscriptionPeriod? {
        guard let intro = product.introductoryDiscount, intro.paymentMode == .freeTrial else { return nil }
        let eligible: Bool
        if usesRevenueCat {
            eligible = await Purchases.shared.checkTrialOrIntroDiscountEligibility(product: product) == .eligible
        } else {
            eligible = await product.sk2Product?.subscription?.isEligibleForIntroOffer ?? false
        }
        return eligible ? intro.subscriptionPeriod : nil
    }

    /// `true` se ora l'utente è Pro.
    func purchase(_ product: StoreProduct) async -> Bool {
        let result: String
        do {
            if usesRevenueCat {
                let data = try await Purchases.shared.purchase(product: product)
                revenueCatPro = data.customerInfo.entitlements[AppConfig.proEntitlement]?.isActive == true
                result = data.userCancelled ? "cancelled" : "purchased"
            } else if let sk2 = product.sk2Product {
                switch try await sk2.purchase() {
                case .success(let verification):
                    if case .verified(let transaction) = verification { await transaction.finish() }
                    result = "purchased"
                case .userCancelled: result = "cancelled"
                case .pending: result = "pending"
                @unknown default: result = "failed"
                }
            } else {
                result = "failed"
            }
        } catch {
            proLog.error("Acquisto Pro non riuscito: \(error.localizedDescription, privacy: .public)")
            result = "failed"
        }
        AppServices.analytics.track(.purchaseResult(product: product.productIdentifier, result: result))
        await refresh()
        return isPro
    }

    func restore() async -> Bool {
        do {
            if usesRevenueCat {
                let info = try await Purchases.shared.restorePurchases()
                revenueCatPro = info.entitlements[AppConfig.proEntitlement]?.isActive == true
            } else {
                try await AppStore.sync()
            }
        } catch {
            proLog.error("Ripristino non riuscito: \(error.localizedDescription, privacy: .public)")
        }
        await refresh()
        if isPro { AppServices.analytics.track(.purchaseResult(product: "restore", result: "restored")) }
        return isPro
    }

    private static func topController() -> UIViewController? {
        let window = UIApplication.shared.connectedScenes
            .compactMap { ($0 as? UIWindowScene)?.keyWindow }
            .first
        var top = window?.rootViewController
        while let presented = top?.presentedViewController { top = presented }
        return top
    }
}
