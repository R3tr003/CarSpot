import SwiftUI
import RevenueCat

/// Paywall nativo di CarSpot Pro (stile Flighty): X in alto a sinistra, cosa si sblocca,
/// piani annuale/mensile, acquisto e ripristino. Solo vantaggi veri: niente promesse future.
struct ProPaywallView: View {
    let source: String
    let store: StorePro
    let onClose: () -> Void

    @Environment(\.openURL) private var openURL
    @State private var products: [StoreProduct] = []
    @State private var selectedID: String?
    @State private var loading = true
    @State private var busy = false
    @State private var purchased = false
    @State private var errorMessage: String?
    /// Prove gratuite a cui l'utente ha diritto, per prodotto.
    @State private var trials: [String: RevenueCat.SubscriptionPeriod] = [:]

    private var selected: StoreProduct? { products.first { $0.productIdentifier == selectedID } }

    var body: some View {
        ZStack(alignment: .topLeading) {
            CSColor.base.ignoresSafeArea()
            ScrollView {
                VStack(alignment: .leading, spacing: CSSpace.lg) {
                    header
                    features
                    plans
                }
                .padding(.horizontal, CSSpace.lg)
                .padding(.top, CSSpace.xxl + CSSpace.md)
                .padding(.bottom, CSSpace.lg)
            }
            .safeAreaInset(edge: .bottom) { footer }
            closeButton
        }
        .task { await load() }
        .onDisappear {
            AppServices.analytics.track(.paywallClosed(source: source, purchased: purchased))
        }
    }

    // MARK: - Blocchi

    private var closeButton: some View {
        Button(action: onClose) {
            Image(systemName: "xmark")
                .font(CSFont.title(17))
                .foregroundStyle(CSColor.ink)
                .frame(width: CSSize.minTap, height: CSSize.minTap)
                .glassEffect(.regular.interactive(), in: .circle)
        }
        .buttonStyle(CSPressStyle())
        .padding(CSSpace.md)
        .accessibilityLabel("Chiudi")
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: CSSpace.sm) {
            Text("CarSpot Pro").eyebrow()
            Text("Sblocca tutto")
                .font(CSFont.display(40))
                .foregroundStyle(CSColor.ink)
            Text("Più catture ogni giorno e nessuna pubblicità tra te e la prossima carta.")
                .font(CSFont.body())
                .foregroundStyle(CSColor.inkSecondary)
        }
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isHeader)
    }

    private var features: some View {
        Surface(.group, padding: nil) {
            VStack(spacing: 0) {
                feature("camera.viewfinder", "5× catture",
                        "\(CaptureQuota.freeDaily * CaptureQuota.proMultiplier) al giorno e \(CaptureQuota.freeWeekly * CaptureQuota.proMultiplier) a settimana, invece di \(CaptureQuota.freeDaily) e \(CaptureQuota.freeWeekly).")
                SurfaceDivider(inset: CSSpace.md + 36 + CSSpace.md)
                feature("rectangle.slash", "Niente pubblicità",
                        "Nessun annuncio dopo gli scatti, mai.")
                SurfaceDivider(inset: CSSpace.md + 36 + CSSpace.md)
                feature("heart.fill", "Sostieni CarSpot",
                        "Ci aiuti a riconoscere sempre più modelli.")
            }
        }
    }

    private func feature(_ icon: String, _ title: LocalizedStringKey, _ detail: LocalizedStringKey) -> some View {
        HStack(alignment: .top, spacing: CSSpace.md) {
            Image(systemName: icon)
                .font(CSFont.body(17))
                .foregroundStyle(CSColor.accent)
                .frame(width: 36, height: 36)
                .background(Circle().fill(CSColor.accent.opacity(0.16)))
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: CSSpace.xxs) {
                Text(title).font(CSFont.title(17)).foregroundStyle(CSColor.ink)
                Text(detail).font(CSFont.caption()).foregroundStyle(CSColor.inkSecondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 0)
        }
        .padding(CSSpace.md)
        .accessibilityElement(children: .combine)
    }

    @ViewBuilder private var plans: some View {
        if loading {
            ProgressView().frame(maxWidth: .infinity)
        } else if products.isEmpty {
            // Senza prodotti (App Store Connect non ancora pronto) il paywall lo dice, non sparisce.
            Text("Gli abbonamenti non sono ancora disponibili. Riprova più tardi.")
                .font(CSFont.caption())
                .foregroundStyle(CSColor.inkSecondary)
        } else {
            VStack(spacing: CSSpace.sm) {
                ForEach(products, id: \.productIdentifier) { product in planRow(product) }
            }
        }
    }

    private func planRow(_ product: StoreProduct) -> some View {
        let isSelected = product.productIdentifier == selectedID
        let yearly = product.subscriptionPeriod?.unit == .year
        return Button {
            selectedID = product.productIdentifier
        } label: {
            HStack(spacing: CSSpace.md) {
                Image(systemName: isSelected ? "checkmark.circle.fill" : "circle")
                    .font(CSFont.title(20))
                    .foregroundStyle(isSelected ? CSColor.accent : CSColor.inkTertiary)
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: CSSpace.xxs) {
                    HStack(spacing: CSSpace.xs) {
                        Text(yearly ? "Annuale" : "Mensile").font(CSFont.title(17)).foregroundStyle(CSColor.ink)
                        if let trial = trials[product.productIdentifier] {
                            Text(Self.trialLabel(trial))
                                .font(CSFont.caption(12).weight(.semibold))
                                .foregroundStyle(CSColor.inkInverse)
                                .padding(.horizontal, CSSpace.xs).padding(.vertical, 2)
                                .background(Capsule().fill(CSColor.accent))
                        }
                    }
                    if yearly, let monthly = product.localizedPricePerMonth {
                        Text("\(monthly) al mese").font(CSFont.caption()).foregroundStyle(CSColor.inkSecondary)
                    }
                }
                Spacer()
                Text(product.localizedPriceString).font(CSFont.title(17)).monospacedDigit().foregroundStyle(CSColor.ink)
            }
            .padding(CSSpace.md)
            .background(RoundedRectangle(cornerRadius: CSRadius.surface, style: .continuous).fill(CSColor.group))
            .overlay {
                RoundedRectangle(cornerRadius: CSRadius.surface, style: .continuous)
                    .strokeBorder(isSelected ? CSColor.accent : CSColor.hairline, lineWidth: isSelected ? 2 : 1)
            }
            .contentShape(.rect)
        }
        .buttonStyle(CSPressStyle())
        .accessibilityAddTraits(isSelected ? .isSelected : [])
        .sensoryFeedback(.selection, trigger: isSelected)
    }

    private var footer: some View {
        VStack(spacing: CSSpace.sm) {
            if let errorMessage {
                Text(errorMessage).font(CSFont.caption()).foregroundStyle(CSColor.danger)
            }
            PrimaryButton(title: ctaTitle) {
                guard let selected, !busy else { return }
                Task { await buy(selected) }
            }
            .disabled(selected == nil || busy)
            .opacity(selected == nil ? 0.5 : 1)
            HStack(spacing: CSSpace.lg) {
                Button("Ripristina acquisti") { Task { await restore() } }
                    .disabled(busy)
                Link("Termini", destination: AppConfig.termsURL)
                Link("Privacy", destination: AppConfig.privacyURL)
            }
            .font(CSFont.caption())
            .foregroundStyle(CSColor.inkSecondary)
            .frame(minHeight: CSSize.minTap)
            if let selected, let trial = trials[selected.productIdentifier] {
                Text("\(Self.trialLabel(trial)), poi \(selected.localizedPriceString) \(Self.periodLabel(selected)). Nessun addebito se disdici prima della fine della prova.")
                    .font(CSFont.caption(11))
                    .foregroundStyle(CSColor.inkSecondary)
                    .multilineTextAlignment(.center)
            }
            Text("Si rinnova da solo. Disdici quando vuoi nelle Impostazioni di iPhone, almeno 24 ore prima del rinnovo.")
                .font(CSFont.caption(11))
                .foregroundStyle(CSColor.inkTertiary)
                .multilineTextAlignment(.center)
        }
        .padding(.horizontal, CSSpace.lg)
        .padding(.top, CSSpace.sm)
        .background(CSColor.base)
    }

    // MARK: - Azioni

    private func load() async {
        products = await store.plans()
        selectedID = products.first?.productIdentifier
        for product in products {
            if let trial = await store.freeTrial(of: product) { trials[product.productIdentifier] = trial }
        }
        loading = false
    }

    private var ctaTitle: LocalizedStringKey {
        if busy { return "Un momento…" }
        if let selected, trials[selected.productIdentifier] != nil { return "Inizia la prova gratuita" }
        return "Diventa Pro"
    }

    /// "7 giorni gratis", "1 mese gratis"… (le prove sono di giorni, settimane o mesi).
    private static func trialLabel(_ period: RevenueCat.SubscriptionPeriod) -> LocalizedStringKey {
        switch period.unit {
        case .day: "\(period.value) giorni gratis"
        case .week: "\(period.value * 7) giorni gratis"
        case .month: period.value == 1 ? "1 mese gratis" : "\(period.value) mesi gratis"
        case .year: "1 anno gratis"
        @unknown default: "Prova gratuita"
        }
    }

    private static func periodLabel(_ product: StoreProduct) -> LocalizedStringKey {
        product.subscriptionPeriod?.unit == .year ? "all'anno" : "al mese"
    }

    private func buy(_ product: StoreProduct) async {
        busy = true
        errorMessage = nil
        defer { busy = false }
        if await store.purchase(product) {
            purchased = true
            onClose()
        }
    }

    private func restore() async {
        busy = true
        errorMessage = nil
        defer { busy = false }
        if await store.restore() {
            purchased = true
            onClose()
        } else {
            errorMessage = String(localized: "Nessun abbonamento Pro da ripristinare su questo Apple ID.")
        }
    }
}
