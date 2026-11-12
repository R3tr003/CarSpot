import SwiftUI

/// Onboarding in stile Flighty/Wheelz: una pagina di intro statica (la macchina)
/// e poi pagine animate che raccontano cosa fa l'app. Allo "Skip" o all'ultima
/// pagina si arriva al login. L'ultima pagina chiede il consenso alle statistiche
/// anonime (GDPR): non si può saltare.
struct OnboardingFlow: View {
    var onFinished: () -> Void

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var page = 0
    private let pageCount = 5
    /// Cambio pagina: molla senza rimbalzo.
    private var pageSpring: Animation {
        reduceMotion ? .easeOut(duration: 0.2) : .spring(duration: 0.35, bounce: 0)
    }
    private var consentPage: Int { pageCount - 1 }

    var body: some View {
        ZStack {
            // Sfondo neutro: fondo pieno sulla prima pagina, puntini grigi sulle altre
            // (il colore resta alle carte). I puntini restano in gerarchia e si scambiano con l'opacità.
            CSColor.base.ignoresSafeArea()
            DottedBackdrop(tint: CSColor.inkSecondary, isPaused: page == 0)
                .ignoresSafeArea()
                .opacity(page == 0 ? 0 : 1)
            // Vale anche per lo swipe, che non passa da `withAnimation`: niente stacco secco.
            .animation(pageSpring, value: page)

            VStack(spacing: 0) {
                // Skip in alto a destra; sull'ultima pagina non c'è (la riga tiene l'altezza).
                HStack {
                    Spacer()
                    if page != consentPage {
                        Button("Salta") {
                            // Il consenso non si salta in silenzio: si va alla sua pagina.
                            withAnimation(pageSpring) { page = consentPage }
                        }
                        .font(CSFont.caption(14))
                        .foregroundStyle(CSColor.inkSecondary)
                        .frame(minWidth: CSSize.minTap, minHeight: CSSize.minTap)
                        .contentShape(.rect)
                        .accessibilityHint("Va alla richiesta di consenso")
                        .transition(.opacity)
                    }
                }
                .frame(minHeight: CSSize.minTap)
                .padding(.trailing, CSSpace.lg)
                .padding(.top, CSSpace.xs)
                .animation(pageSpring, value: page)

                TabView(selection: $page) {
                    IntroCarPage().tag(0)
                    StatsPage().tag(1)
                    CollectionPage(active: page == 2).tag(2)
                    FriendsPage(active: page == 3).tag(3)
                    ConsentPage().tag(4)
                }
                .tabViewStyle(.page(indexDisplayMode: .never))

                // Indicatore + CTA.
                VStack(spacing: CSSpace.lg) {
                    PageDots(count: pageCount, index: page)

                    if page == consentPage {
                        VStack(spacing: CSSpace.sm) {
                            // Due scelte di pari peso: stesso componente.
                            GhostButton(title: "Consenti statistiche anonime") { finish(with: .granted) }
                            GhostButton(title: "Non consentire") { finish(with: .denied) }
                        }
                        .padding(.horizontal, CSSpace.xl)
                    } else {
                        PrimaryButton(title: "Avanti", icon: "arrow.right") {
                            withAnimation(pageSpring) { page += 1 }
                        }
                        .padding(.horizontal, CSSpace.xl)
                    }
                }
                .padding(.bottom, CSSpace.xxl)
            }
        }
        // Il consenso arriva all'ultima pagina: di norma l'evento viene scartato (resta per completezza).
        .onChange(of: page, initial: true) { _, new in
            AppServices.analytics.track(.onboardingStepViewed(step: new))
        }
    }

    /// Salva la scelta (solo ora può partire qualcosa verso Mixpanel) e chiude l'onboarding.
    private func finish(with consent: AnalyticsConsent) {
        onFinished()
        // Dopo la transizione: col consenso partono Sentry e Firebase, sincroni sul main thread.
        // Se l'app si chiude prima, il consenso resta `unknown`: non parte nulla.
        Task {
            try? await Task.sleep(for: .milliseconds(500))
            AppServices.analytics.setConsent(consent)
            // Primo evento tracciato: solo se concesso (altrimenti non parte nulla).
            if consent == .granted { AppServices.analytics.track(.consentGiven(granted: true, origin: "onboarding")) }
            AppServices.analytics.track(.onboardingCompleted)
        }
    }
}

// MARK: - Pagina 0 · Intro statica (la macchina)

private struct IntroCarPage: View {
    var body: some View {
        VStack(spacing: CSSpace.lg) {
            Spacer()
            // Marchio dell'app, senza alone: la stessa altezza della vecchia intro.
            BrandMark(width: 220)
                .frame(height: 320)

            VStack(spacing: CSSpace.sm) {
                Text("CarSpot").eyebrow(CSColor.accent)
                Text("Ogni auto è una carta da prendere")
                    .font(CSFont.display(34))
                    .multilineTextAlignment(.center)
                    .foregroundStyle(CSColor.ink)
                Text("Fotografa le auto che incroci, scopri la loro rarità e costruisci la tua collezione.")
                    .font(CSFont.body(15))
                    .multilineTextAlignment(.center)
                    .foregroundStyle(CSColor.inkSecondary)
                    .padding(.horizontal, CSSpace.xl)
            }
            Spacer()
        }
    }
}

// MARK: - Pagina 1 · Una carta vera con i suoi numeri

private struct StatsPage: View {
    var body: some View {
        OnboardingScaffold(
            eyebrow: "Riconoscimento",
            title: "Ogni scatto ha le sue statistiche",
            subtitle: "Potenza, accelerazione e velocità arrivano dalla scheda del modello che hai fotografato."
        ) {
            SpotCardView(card: OnboardingSamples.statsCard, catalog: OnboardingSamples.statsCatalog)
                .frame(width: OnboardingSamples.bigCardWidth)
                .accessibilityHidden(true)
        }
    }
}

/// Carte d'esempio dell'onboarding: le stesse `SpotCardView` della collezione.
private enum OnboardingSamples {
    static let bigCardWidth: CGFloat = 230
    static let smallCardWidth: CGFloat = 150
    static let statsCard = SpotCard.sample[1]          // Alfa Romeo Giulia Quadrifoglio, Epica
    static let collection = [SpotCard.sample[3], SpotCard.sample[0]]   // Comune e Leggendaria
    /// Scheda della Giulia Quadrifoglio (510 CV, 0–100 in 3,9 s, 307 km/h), senza immagine:
    /// l'onboarding gira prima che il catalogo sia caricato.
    static let statsCatalog = CardCatalogInfo(
        modelId: "onboarding", name: "Giulia Quadrifoglio", yearStart: 2016, yearEnd: nil,
        image: nil, bodyType: .berlina,
        details: CatalogModelDetails(
            modelId: "onboarding", segment: .d, powertrains: [.petrol],
            powerKwMin: nil, powerKwMax: 375, topSpeedKmh: 307, accelerationS: 3.9,
            lengthMm: nil, weightKg: nil, seats: nil, priceEurFrom: nil, unitsBuilt: nil,
            designer: nil, builtIn: [], generations: [],
            descriptionIt: nil, descriptionEn: nil, funFactIt: nil, funFactEn: nil,
            dataQuality: "verified", updatedAt: .distantPast
        )
    )
}

// MARK: - Pagina 2 · Collezione

private struct CollectionPage: View {
    var active: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var appear = false
    var body: some View {
        OnboardingScaffold(
            eyebrow: "Collezione",
            title: "Riempi il tuo garage",
            subtitle: "Ogni carta entra nella tua collezione. Le leggendarie brillano con il foil olografico."
        ) {
            HStack(spacing: CSSpace.sm) {
                ForEach(Array(OnboardingSamples.collection.enumerated()), id: \.offset) { i, card in
                    SpotCardView(card: card, density: .medium, compact: true)
                        .frame(width: OnboardingSamples.smallCardWidth)
                        // Con Reduce Motion solo dissolvenza.
                        .offset(y: appear || reduceMotion ? 0 : CSSpace.xl)
                        .opacity(appear ? 1 : 0)
                        .animation(
                            reduceMotion ? .easeOut(duration: 0.3)
                                : .spring(duration: 0.5, bounce: 0).delay(Double(i) * 0.06),
                            value: appear
                        )
                }
            }
            .accessibilityHidden(true)
        }
        .onChange(of: active, initial: true) { _, now in appear = now }
    }
}

// MARK: - Pagina 3 · Amici / mappa animata

private struct FriendsPage: View {
    var active: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var appear = false
    var body: some View {
        OnboardingScaffold(
            eyebrow: "Territorio",
            title: "Conquista il quartiere",
            subtitle: "Vedi dove sono stati fatti gli avvistamenti e sfida gli altri spotter sulla mappa."
        ) {
            ZStack {
                ForEach(0..<6, id: \.self) { i in
                    let angle = Double(i) / 6 * .pi * 2
                    Circle()
                        .fill(Rarity.allCases[i % 4].linearGradient)
                        .frame(width: 46, height: 46)
                        .overlay(Image(systemName: "car.fill").font(.system(size: 16, weight: .bold)).foregroundStyle(CSColor.inkOnBright))
                        // Con Reduce Motion i cerchi stanno già in posizione: solo opacità.
                        .offset(
                            x: appear || reduceMotion ? cos(angle) * 92 : 0,
                            y: appear || reduceMotion ? sin(angle) * 92 : 0
                        )
                        .opacity(appear ? 1 : 0)
                        .animation(
                            reduceMotion ? .easeOut(duration: 0.3)
                                : .spring(duration: 0.5, bounce: 0).delay(Double(i) * 0.04),
                            value: appear
                        )
                }
                Circle()
                    .fill(CSColor.accent)
                    .frame(width: 58, height: 58)
                    .overlay(Image(systemName: "mappin.and.ellipse").font(.system(size: 22, weight: .bold)).foregroundStyle(CSColor.inkInverse))
            }
            .frame(height: 240)
            .accessibilityHidden(true)
        }
        .onChange(of: active, initial: true) { _, now in appear = now }
    }
}

// MARK: - Pagina 4 · Consenso statistiche anonime

private struct ConsentPage: View {
    var body: some View {
        OnboardingScaffold(
            eyebrow: "Privacy",
            title: "Ci aiuti a migliorare CarSpot?",
            subtitle: "Raccogliamo statistiche anonime d'uso: quali schermate usi e quante carte raccogli per rarità. Puoi cambiare idea quando vuoi in Profilo."
        ) {
            GlassPanel {
                VStack(alignment: .leading, spacing: CSSpace.md) {
                    row("eye.slash.fill", "Mai foto, targhe o posizione")
                    row("globe.europe.africa.fill", "Dati conservati in Europa")
                    row("slider.horizontal.3", "Modificabile in ogni momento")
                }
            }
            .padding(.horizontal, CSSpace.lg)
        }
    }

    private func row(_ icon: String, _ text: LocalizedStringKey) -> some View {
        HStack(spacing: CSSpace.md) {
            Image(systemName: icon)
                .font(CSFont.title(16))
                .foregroundStyle(CSColor.accent)
                .frame(minWidth: CSSpace.lg)
                .accessibilityHidden(true)
            Text(text)
                .font(CSFont.body(14))
                .foregroundStyle(CSColor.ink)
            Spacer(minLength: 0)
        }
    }
}

// MARK: - Scaffold condiviso delle pagine animate

private struct OnboardingScaffold<Content: View>: View {
    var eyebrow: LocalizedStringKey
    var title: LocalizedStringKey
    var subtitle: LocalizedStringKey
    @ViewBuilder var content: Content

    var body: some View {
        GeometryReader { geo in
            ScrollView {
                page.frame(maxWidth: .infinity, minHeight: geo.size.height)
            }
            .scrollBounceBehavior(.basedOnSize)
        }
    }

    private var page: some View {
        VStack(spacing: CSSpace.xl) {
            Spacer(minLength: 0)
            content
            VStack(spacing: CSSpace.sm) {
                Text(eyebrow).eyebrow(CSColor.accent)
                Text(title)
                    .font(CSFont.display(32))
                    .multilineTextAlignment(.center)
                    .foregroundStyle(CSColor.ink)
                Text(subtitle)
                    .font(CSFont.body(15))
                    .multilineTextAlignment(.center)
                    .foregroundStyle(CSColor.inkSecondary)
                    .padding(.horizontal, CSSpace.xl)
            }
            Spacer(minLength: 0)
        }
    }
}

// MARK: - Dots

private struct PageDots: View {
    var count: Int
    var index: Int
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    var body: some View {
        HStack(spacing: CSSpace.xs) {
            ForEach(0..<count, id: \.self) { i in
                Capsule()
                    .fill(i == index ? CSColor.accent : CSColor.inkTertiary.opacity(0.5))
                    .frame(width: i == index ? 22 : 7, height: 7)
                    .animation(reduceMotion ? nil : .spring(duration: 0.35, bounce: 0), value: index)
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Pagina \(index + 1) di \(count)")
    }
}

#Preview {
    OnboardingFlow(onFinished: {})
}
