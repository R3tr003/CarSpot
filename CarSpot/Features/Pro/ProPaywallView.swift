import SwiftUI
import RevenueCat

/// Paywall nativo di CarSpot Pro, a tutto schermo: in alto le carte (tre varianti a rotazione,
/// `ProHero`), poi i vantaggi, i piani e l'acquisto. È l'unico paywall dell'app; prezzi e prova
/// gratuita arrivano da RevenueCat. Solo vantaggi veri, niente promesse.
struct ProPaywallView: View {
    let source: String
    let store: StorePro
    let hero: ProHero
    let onClose: () -> Void

    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @ScaledMetric(relativeTo: .body) private var iconSize: CGFloat = 32
    @State private var plans: [ProPlan] = []
    @State private var selectedID: String?
    @State private var loading = true
    @State private var busy = false
    @State private var purchased = false
    @State private var message: Message?
    @State private var appeared = false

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
        // Tutto in una schermata, le carte prendono lo spazio che resta. Lo scroll è solo il
        // ripiego per caratteri grandi o iPhone piccoli.
        VStack(spacing: 0) {
            // Fuori dallo scroll: la X resta sempre visibile.
            header
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, CSSpace.lg)
                .padding(.top, CSSpace.xs)
            ViewThatFits(in: .vertical) {
                page(heroHeight: nil)
                ScrollView { page(heroHeight: 220) }
                    .scrollBounceBehavior(.basedOnSize)
            }
        }
        .safeAreaInset(edge: .bottom, spacing: 0) { footer }
        .background(CSColor.base.ignoresSafeArea())
        .task {
            appeared = true
            await load()
        }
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

    /// `heroHeight` nil = carte elastiche tra 190 e 300 pt (pagina fissa).
    private func page(heroHeight: CGFloat?) -> some View {
        VStack(alignment: .leading, spacing: CSSpace.md) {
            // Con i caratteri molto grandi le carte lasciano posto al testo.
            if !typeSize.isAccessibilitySize {
                ProHeroView(hero: hero)
                    .frame(minHeight: heroHeight ?? 190, maxHeight: heroHeight ?? 300)
                    .padding(.horizontal, -CSSpace.lg)  // il nastro va da bordo a bordo
            }
            benefits
            // Con i caratteri molto grandi i piani scorrono: fissi in basso coprirebbero tutto.
            if typeSize.isAccessibilitySize { planPicker }
        }
        .padding(.horizontal, CSSpace.lg)
        .padding(.top, CSSpace.sm)
        .padding(.bottom, CSSpace.sm)
        .frame(maxHeight: .infinity, alignment: .top)
    }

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
        .accessibilityLabel("Chiudi")
    }

    /// X e titolo sulla stessa riga, sopra le carte: la X non finisce mai sopra il nastro.
    /// Il sottotitolo non c'è: le tre righe dei vantaggi dicono la stessa cosa.
    private var header: some View {
        HStack(spacing: CSSpace.sm) {
            closeButton
            Text("CarSpot Pro")
                .font(CSFont.display(30))
                .foregroundStyle(CSColor.ink)
                .lineLimit(1)
                .minimumScaleFactor(0.8)
                .accessibilityAddTraits(.isHeader)
                .modifier(EnterUp(index: 0, shown: appeared))
        }
    }

    // MARK: - Vantaggi

    private var benefits: some View {
        let daily = CaptureQuota.freeDaily * CaptureQuota.proMultiplier
        let weekly = CaptureQuota.freeWeekly * CaptureQuota.proMultiplier
        return VStack(alignment: .leading, spacing: CSSpace.sm) {
            benefit(1, icon: "camera.fill", title: "\(daily) catture al giorno", free: "\(CaptureQuota.freeDaily)")
            benefit(2, icon: "calendar", title: "\(weekly) catture a settimana", free: "\(CaptureQuota.freeWeekly)")
            benefit(3, icon: "rectangle.badge.xmark", title: "Niente pubblicità", free: nil)
        }
    }

    private func benefit(_ index: Int, icon: String, title: LocalizedStringKey, free: String?) -> some View {
        // Una riga sola per vantaggio: il confronto col Gratis sta a destra.
        HStack(spacing: CSSpace.sm) {
            Image(systemName: icon)
                .font(CSFont.body(15).weight(.semibold))
                .foregroundStyle(CSColor.accent)
                .frame(width: iconSize, height: iconSize)
                .background(CSColor.accent.opacity(0.14), in: .circle)
                .accessibilityHidden(true)
            Text(title)
                .font(CSFont.title(17))
                .foregroundStyle(CSColor.ink)
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: CSSpace.xs)
            if let free {
                Text("Gratis: \(free)")
                    .font(CSFont.caption())
                    .foregroundStyle(CSColor.inkSecondary)
            }
        }
        .accessibilityElement(children: .combine)
        .modifier(EnterUp(index: index, shown: appeared))
    }

    // MARK: - Piani

    @ViewBuilder private var planPicker: some View {
        if loading {
            VStack(spacing: CSSpace.sm) {
                ForEach(0..<2, id: \.self) { _ in
                    SkeletonBlock(cornerRadius: CSRadius.surface).frame(height: 60)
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
            .frame(minHeight: 60)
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

// MARK: - Entrata

/// Sale di poco e compare, sfasato di 70 ms per elemento. Riduci movimento: solo dissolvenza.
private struct EnterUp: ViewModifier {
    let index: Int
    let shown: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func body(content: Content) -> some View {
        content
            .opacity(shown ? 1 : 0)
            .offset(y: shown || reduceMotion ? 0 : 14)
            .animation(.spring(duration: 0.5, bounce: 0).delay(0.2 + Double(index) * 0.07), value: shown)
    }
}

// MARK: - Carte in alto

/// Le tre varianti del paywall, mostrate a rotazione: ogni apertura passa alla successiva.
enum ProHero: Int, CaseIterable {
    /// Tre carte a ventaglio, la Leggendaria al centro col foil che segue il telefono.
    case fan
    /// Una carta Leggendaria grande che si inclina.
    case card
    /// Due file di carte che scorrono in direzioni opposte.
    case strip

    private static let key = "pro.paywallHero"

    static func next() -> ProHero {
        let count = UserDefaults.standard.integer(forKey: key)
        UserDefaults.standard.set(count + 1, forKey: key)
        return ProHero(rawValue: count % allCases.count) ?? .fan
    }
}

/// Carte d'esempio: modelli presenti nel catalogo (immagine vera), rarità miste.
@MainActor
private enum ProSamples {
    static let legend = SpotCard.sample[4]   // Porsche 911, Leggendaria
    static let epic = SpotCard.sample[1]     // Alfa Romeo Giulia, Epica
    static let rare = SpotCard.sample[2]     // Golf GTI, Rara
    /// Una per rarità: Golf, Giulia, 911, Panda (la Delta non ha immagine nel catalogo).
    static let strip = [2, 1, 4, 3].map { SpotCard.sample[$0] }

    /// Catalogo dal bundle e immagini in cache prima che le carte compaiano: il paywall
    /// d'apertura arriva prima che il Garage carichi il catalogo, e senza vedrebbe le sagome.
    static func prefetch() async {
        await CatalogStore.shared.loadLocal()
        var jobs = strip.map { ($0, 400) }
        jobs.append((legend, 800))   // carta grande (variante B)
        let urls = jobs.compactMap { card, pixel in
            info(card)?.image.flatMap { CatalogStore.shared.imageURL(for: $0) }.map { ($0, pixel) }
        }
        await withTaskGroup(of: Void.self) { group in
            for (url, pixel) in urls {
                group.addTask { _ = await CatalogImageLoader.shared.image(for: url, maxPixel: pixel) }
            }
        }
    }

    /// Scheda del catalogo; `nil` finché il catalogo non è caricato (resta la sagoma).
    static func info(_ card: SpotCard) -> CardCatalogInfo? {
        CatalogStore.shared.matcher.flatMap {
            CardCatalogInfo.resolve(make: card.make, model: card.model, year: card.year, matcher: $0)
        }
    }
}

private struct ProHeroView: View {
    let hero: ProHero
    /// Le carte entrano solo con le immagini pronte (o dopo 1,5 s, per esempio offline).
    @State private var ready = false

    var body: some View {
        GeometryReader { geo in
            Group {
                if ready {
                    switch hero {
                    case .fan: FanHero(height: geo.size.height)
                    case .card: SingleCardHero(height: geo.size.height)
                    case .strip: StripHero(height: geo.size.height)
                    }
                }
            }
            .frame(width: geo.size.width, height: geo.size.height)
        }
        .accessibilityHidden(true)
        .task {
            await withTaskGroup(of: Void.self) { group in
                group.addTask { await ProSamples.prefetch() }
                group.addTask { try? await Task.sleep(for: .seconds(1.5)) }
                await group.next()
                group.cancelAll()
            }
            ready = true
        }
    }
}

/// Carta che si inclina da sola una volta per mostrare il materiale, poi segue il giroscopio
/// (come nel reveal). Niente dito: dentro lo scroll ruberebbe il trascinamento.
private struct TiltingCard: View {
    let card: SpotCard
    var density: SpotCardView.Density = .full
    var delay: Duration = .milliseconds(700)

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var tilt = CardTilt()
    @State private var motion = MotionManager()
    @State private var pitchBase: Double?

    var body: some View {
        SpotCardView(card: card, catalog: ProSamples.info(card),
                     roll: max(-1, min(1, tilt.x / CardTilt.limit)),
                     pitch: max(-1, min(1, tilt.y / CardTilt.limit)),
                     density: density)
            .rotation3DEffect(.degrees(tilt.x), axis: (x: 0, y: 1, z: 0), perspective: 0.55)
            .rotation3DEffect(.degrees(tilt.y), axis: (x: 1, y: 0, z: 0), perspective: 0.55)
            .task {
                guard !reduceMotion else { return }
                guard (try? await Task.sleep(for: delay)) != nil else { return }
                tilt.setAuto(x: 9, y: -4)
                guard (try? await Task.sleep(for: .milliseconds(1100))) != nil else { return }
                tilt.setAuto(x: 0, y: 0)
                motion.start()
                pitchBase = motion.pitch
            }
            .onChange(of: [motion.roll, motion.pitch]) { _, _ in
                guard let base = pitchBase else { return }
                // ±8° a fondo scala; il beccheggio è relativo a come si tiene il telefono.
                let pitch = max(-1, min(1, motion.pitch - base))
                tilt.setGyro(x: motion.roll * 8, y: -pitch * 8)
            }
            .onDisappear {
                tilt.stop()
                motion.stop()
            }
    }
}

/// A · Rara ed Epica si aprono ai lati, la Leggendaria sale al centro.
private struct FanHero: View {
    let height: CGFloat
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var open = false

    var body: some View {
        let center = height * 0.9 * 0.7
        let side = center * 0.84
        ZStack {
            sideCard(ProSamples.rare, width: side, direction: -1)
            sideCard(ProSamples.epic, width: side, direction: 1)
            TiltingCard(card: ProSamples.legend, density: .small, delay: .milliseconds(900))
                .frame(width: center)
                .offset(y: open || reduceMotion ? 0 : height * 0.12)
                .opacity(open ? 1 : 0)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .onAppear {
            withAnimation(reduceMotion ? .easeOut(duration: 0.3) : .spring(duration: 0.8, bounce: 0).delay(0.1)) {
                open = true
            }
        }
    }

    private func sideCard(_ card: SpotCard, width: CGFloat, direction: CGFloat) -> some View {
        let fanned = open || reduceMotion
        return SpotCardView(card: card, catalog: ProSamples.info(card), density: .small, compact: true)
            .frame(width: width)
            .rotationEffect(.degrees(fanned ? 8 * direction : 0), anchor: .bottom)
            .offset(x: fanned ? width * 0.5 * direction : 0, y: fanned ? height * 0.05 : height * 0.1)
            .opacity(open ? 1 : 0)
    }
}

/// B · Una sola carta grande che sale e prende luce.
private struct SingleCardHero: View {
    let height: CGFloat
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var shown = false

    var body: some View {
        let width = height * 0.95 * 0.7
        // Sotto ~170 pt la densità media tronca marca e rarità.
        TiltingCard(card: ProSamples.legend, density: width < 170 ? .small : width < 220 ? .medium : .full)
            .frame(width: width)
            .scaleEffect(shown || reduceMotion ? 1 : 0.9)
            .offset(y: shown || reduceMotion ? 0 : height * 0.15)
            .opacity(shown ? 1 : 0)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .onAppear {
                withAnimation(reduceMotion ? .easeOut(duration: 0.3) : .spring(duration: 0.7, bounce: 0).delay(0.1)) {
                    shown = true
                }
            }
    }
}

/// C · Una fila di carte che sfila lenta. L'animazione è una sola (lineare, ripetuta)
/// sull'offset, quindi le carte non si ridisegnano a ogni frame. Riduci movimento: fila ferma.
/// Una fila e non due: nell'altezza disponibile due file darebbero carte troppo piccole
/// (testi troncati) e uscirebbero dal riquadro.
private struct StripHero: View {
    let height: CGFloat
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var moving = false
    @State private var shown = false

    /// Punti al secondo.
    private static let speed: CGFloat = 18

    var body: some View {
        let gap = CSSpace.sm
        let width = (height - 2 * CSSpace.sm) * 0.7
        let cards = ProSamples.strip.map { ($0, ProSamples.info($0)) }
        let loop = CGFloat(cards.count) * (width + gap)
        row(cards, width: width, gap: gap)
            .offset(x: moving ? -loop : 0)
            .padding(.vertical, CSSpace.sm)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
            .clipped()
            .opacity(shown ? 1 : 0)
            .onAppear {
                withAnimation(.easeOut(duration: 0.6)) { shown = true }
                guard !reduceMotion else { return }
                withAnimation(.linear(duration: loop / Self.speed).repeatForever(autoreverses: false)) {
                    moving = true
                }
            }
    }

    /// Tre giri della stessa fila (con carte piccole un giro è più stretto dello schermo):
    /// a fine corsa l'animazione riparte senza salto visibile.
    private func row(_ cards: [(SpotCard, CardCatalogInfo?)], width: CGFloat, gap: CGFloat) -> some View {
        HStack(spacing: gap) {
            ForEach(0..<cards.count * 3, id: \.self) { i in
                SpotCardView(card: cards[i % cards.count].0, catalog: cards[i % cards.count].1,
                             density: .small, compact: true)
                    .frame(width: width)
            }
        }
        .fixedSize()
    }
}
