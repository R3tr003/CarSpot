import SwiftUI
import RevenueCat

/// Paywall nativo di CarSpot Pro: confronto Gratis/Pro, piani e acquisto. È l'unico paywall
/// dell'app; prezzi e prova gratuita arrivano da RevenueCat. Solo vantaggi veri, niente promesse.
struct ProPaywallView: View {
    let source: String
    let store: StorePro
    let onClose: () -> Void

    @Environment(\.dynamicTypeSize) private var typeSize
    @ScaledMetric(relativeTo: .title2) private var columnWidth: CGFloat = 76
    @State private var plans: [ProPlan] = []
    @State private var selectedID: String?
    @State private var loading = true
    @State private var busy = false
    @State private var purchased = false
    @State private var message: Message?

    private struct Message {
        let text: LocalizedStringKey
        var isError = true
    }

    private var selected: ProPlan? { plans.first { $0.id == selectedID } }

    private var savings: Int? {
        guard let yearly = plans.first(where: \.isYearly), let monthly = plans.first(where: { !$0.isYearly }),
              monthly.product.subscriptionPeriod?.unit == .month else { return nil }
        return ProPlan.savingsPercent(yearly: yearly.product.price, monthly: monthly.product.price)
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: CSSpace.lg) {
                header
                comparison
                // Con i caratteri molto grandi i piani scorrono: fissi in basso coprirebbero tutto.
                if typeSize.isAccessibilitySize { planPicker }
            }
            .padding(.horizontal, CSSpace.lg)
            .padding(.top, CSSpace.md + CSSize.minTap + CSSpace.md)
            .padding(.bottom, CSSpace.lg)
        }
        .scrollBounceBehavior(.basedOnSize)
        .safeAreaInset(edge: .bottom, spacing: 0) { footer }
        .background(CSColor.base.ignoresSafeArea())
        .overlay(alignment: .topLeading) { closeButton }
        .interactiveDismissDisabled(busy)
        .task { await load() }
        // Acquisto in attesa approvato mentre il paywall è ancora aperto.
        .onChange(of: store.isPro) { _, isPro in
            guard isPro, !busy else { return }
            purchased = true
            onClose()
        }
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
        .disabled(busy)
        .padding(CSSpace.md)
        .accessibilityLabel("Chiudi")
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: CSSpace.xs) {
            Text("CarSpot Pro")
                .font(CSFont.display(34))
                .foregroundStyle(CSColor.ink)
                .accessibilityAddTraits(.isHeader)
            Text("Cinque volte più catture e nessuna pubblicità.")
                .font(CSFont.body())
                .foregroundStyle(CSColor.inkSecondary)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    // MARK: - Confronto

    private var comparison: some View {
        Surface(.group, padding: nil) {
            VStack(spacing: 0) {
                if !typeSize.isAccessibilitySize {
                    HStack(spacing: 0) {
                        Spacer()
                        Text("Gratis").foregroundStyle(CSColor.inkSecondary).frame(width: columnWidth)
                        Text("Pro").foregroundStyle(CSColor.ink).frame(width: columnWidth)
                    }
                    .font(CSFont.title(15))
                    .padding(.vertical, CSSpace.sm)
                    .accessibilityHidden(true)
                    SurfaceDivider()
                }
                row("Catture al giorno", free: "\(CaptureQuota.freeDaily)",
                    pro: "\(CaptureQuota.freeDaily * CaptureQuota.proMultiplier)")
                SurfaceDivider()
                row("Catture a settimana", free: "\(CaptureQuota.freeWeekly)",
                    pro: "\(CaptureQuota.freeWeekly * CaptureQuota.proMultiplier)")
                SurfaceDivider()
                row("Pubblicità", free: String(localized: "Sì"), pro: String(localized: "No"))
            }
            // La colonna Pro è una fascia continua dall'intestazione all'ultima riga.
            .background(alignment: .trailing) {
                if !typeSize.isAccessibilitySize {
                    CSColor.accent.opacity(0.14).frame(width: columnWidth)
                }
            }
        }
    }

    private func row(_ label: LocalizedStringKey, free: String, pro: String) -> some View {
        let isNumber = Int(pro) != nil  // il carattere arrotondato è solo per i numeri
        return Group {
            if typeSize.isAccessibilitySize {
                VStack(alignment: .leading, spacing: CSSpace.xxs) {
                    Text(label).font(CSFont.body()).foregroundStyle(CSColor.ink)
                    Text("Pro: \(pro)").font(CSFont.title(22)).foregroundStyle(CSColor.ink)
                    Text("Gratis: \(free)").font(CSFont.body()).foregroundStyle(CSColor.inkSecondary)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(CSSpace.md)
            } else {
                HStack(spacing: 0) {
                    Text(label)
                        .font(CSFont.body())
                        .foregroundStyle(CSColor.ink)
                        .fixedSize(horizontal: false, vertical: true)
                        .padding(.leading, CSSpace.md)
                        .frame(maxWidth: .infinity, alignment: .leading)
                    Text(free)
                        .font(isNumber ? CSFont.numeric(17) : CSFont.body(17))
                        .foregroundStyle(CSColor.inkSecondary)
                        .frame(width: columnWidth)
                    Text(pro)
                        .font(isNumber ? CSFont.numeric(22) : CSFont.title(17))
                        .foregroundStyle(CSColor.ink)
                        .frame(width: columnWidth)
                }
                .padding(.vertical, CSSpace.md)
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(label)
        .accessibilityValue("Gratis: \(free). Pro: \(pro).")
    }

    // MARK: - Piani

    @ViewBuilder private var planPicker: some View {
        if loading {
            VStack(spacing: CSSpace.sm) {
                ForEach(0..<2, id: \.self) { _ in
                    SkeletonBlock(cornerRadius: CSRadius.surface).frame(height: 68)
                }
            }
            .skeletonLoading()
        } else if plans.isEmpty {
            // Offline o prodotti non ancora pronti: il paywall lo dice e lascia riprovare.
            VStack(spacing: CSSpace.sm) {
                Text("Non riesco a caricare gli abbonamenti. Controlla la connessione e riprova.")
                    .font(CSFont.caption())
                    .foregroundStyle(CSColor.inkSecondary)
                    .multilineTextAlignment(.center)
                GhostButton(title: "Riprova") { Task { await load() } }
            }
        } else {
            VStack(spacing: CSSpace.sm) {
                ForEach(plans) { plan in planRow(plan) }
            }
            .sensoryFeedback(.selection, trigger: selectedID) { old, _ in old != nil }
        }
    }

    private func planRow(_ plan: ProPlan) -> some View {
        let isSelected = plan.id == selectedID
        let shape = RoundedRectangle(cornerRadius: CSRadius.surface, style: .continuous)
        return Button {
            selectedID = plan.id
        } label: {
            HStack(spacing: CSSpace.sm) {
                Image(systemName: isSelected ? "checkmark.circle.fill" : "circle")
                    .font(CSFont.title(20))
                    .foregroundStyle(isSelected ? CSColor.accent : CSColor.inkTertiary)
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: CSSpace.xxs) {
                    Text(plan.isYearly ? "Annuale" : "Mensile")
                        .font(CSFont.title(17))
                        .foregroundStyle(CSColor.ink)
                    if plan.isYearly, let savings {
                        Text("Risparmi il \(savings)%")
                            .font(CSFont.caption())
                            .foregroundStyle(CSColor.accent)
                    }
                }
                Spacer(minLength: CSSpace.xs)
                VStack(alignment: .trailing, spacing: CSSpace.xxs) {
                    Text(plan.product.localizedPriceString)
                        .font(CSFont.title(17))
                        .monospacedDigit()
                        .foregroundStyle(CSColor.ink)
                    Text(plan.isYearly ? "all'anno" : "al mese")
                        .font(CSFont.caption())
                        .foregroundStyle(CSColor.inkSecondary)
                }
            }
            .padding(.horizontal, CSSpace.md)
            .padding(.vertical, CSSpace.sm)
            .frame(minHeight: 68)
            .background(shape.fill(CSColor.group))
            .overlay {
                shape.strokeBorder(isSelected ? CSColor.accent : CSColor.hairline, lineWidth: isSelected ? 2 : 1)
            }
            .contentShape(shape)
        }
        .buttonStyle(CSPressStyle())
        .disabled(busy)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }

    // MARK: - Piede

    private var footer: some View {
        VStack(spacing: CSSpace.sm) {
            if !typeSize.isAccessibilitySize { planPicker }
            if let message {
                Label(message.text, systemImage: message.isError ? "exclamationmark.circle" : "clock")
                    .font(CSFont.caption())
                    .foregroundStyle(message.isError ? CSColor.danger : CSColor.ink)
                    .fixedSize(horizontal: false, vertical: true)
            }
            PrimaryButton(title: ctaTitle) {
                guard let selected, !busy else { return }
                Task { await buy(selected) }
            }
            .disabled(selected == nil || busy)
            .opacity(selected == nil || busy ? 0.5 : 1)
            .padding(.top, CSSpace.xxs)
            if let selected {
                terms(of: selected)
                    .font(CSFont.caption(12))
                    .foregroundStyle(CSColor.inkSecondary)
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
            }
            HStack(spacing: CSSpace.lg) {
                Button { Task { await restore() } } label: { legalLabel("Ripristina acquisti") }
                    .disabled(busy)
                Link(destination: AppConfig.termsURL) { legalLabel("Termini") }
                Link(destination: AppConfig.privacyURL) { legalLabel("Privacy") }
            }
        }
        .padding(.horizontal, CSSpace.lg)
        .padding(.top, CSSpace.sm)
        .background(CSColor.base)
    }

    private func legalLabel(_ title: LocalizedStringKey) -> some View {
        Text(title)
            .font(CSFont.caption(12))
            .foregroundStyle(CSColor.inkSecondary)
            .frame(minHeight: CSSize.minTap)
            .contentShape(.rect)
    }

    /// Cosa si paga e quando, sempre accanto al pulsante (richiesto da Apple).
    private func terms(of plan: ProPlan) -> Text {
        let price = plan.product.localizedPriceString
        return switch (plan.trialLength, plan.isYearly) {
        case (let trial?, true):
            Text("\(trial) gratis, poi \(price) all'anno. Si rinnova da solo, disdici almeno 24 ore prima.")
        case (let trial?, false):
            Text("\(trial) gratis, poi \(price) al mese. Si rinnova da solo, disdici almeno 24 ore prima.")
        case (nil, true):
            Text("\(price) all'anno. Si rinnova da solo, disdici almeno 24 ore prima.")
        case (nil, false):
            Text("\(price) al mese. Si rinnova da solo, disdici almeno 24 ore prima.")
        }
    }

    private var ctaTitle: LocalizedStringKey {
        if busy { return "Un momento…" }
        if let trial = selected?.trialLength { return "Prova gratis per \(trial)" }
        return "Passa a Pro"
    }

    // MARK: - Azioni

    private func load() async {
        loading = true
        plans = await store.plans()
        selectedID = plans.first?.id
        loading = false
    }

    private func buy(_ plan: ProPlan) async {
        busy = true
        message = nil
        defer { busy = false }
        let result = await store.purchase(plan)
        if store.isPro {
            purchased = true
            onClose()
            return
        }
        switch result {
        case .cancelled: break
        case .purchased, .pending:
            message = Message(text: "Acquisto in attesa di conferma. Pro si attiva appena arriva.", isError: false)
        case .offline:
            message = Message(text: "Acquisto non riuscito. Controlla la connessione e riprova.")
        case .notAllowed:
            message = Message(text: "Gli acquisti sono disattivati su questo iPhone. Controlla Tempo di utilizzo nelle Impostazioni.")
        case .alreadyOwned:
            message = Message(text: "Questo Apple ID ha già un abbonamento Pro. Tocca Ripristina acquisti.")
        case .failed:
            message = Message(text: "Pagamento non riuscito. Controlla il metodo di pagamento del tuo Apple ID e riprova.")
        }
    }

    private func restore() async {
        busy = true
        message = nil
        defer { busy = false }
        do {
            if try await store.restore() {
                purchased = true
                onClose()
            } else {
                message = Message(text: "Nessun abbonamento Pro da ripristinare su questo Apple ID.")
            }
        } catch {
            message = Message(text: "Ripristino non riuscito. Controlla la connessione e riprova.")
        }
    }
}
