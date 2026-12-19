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
        .task { await OnboardingSamples.prefetch() }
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

/// Auto d'esempio dell'onboarding: le stesse `SpotCardView` del Garage, con l'immagine del
/// catalogo (snapshot nel bundle, immagini scaricate e messe in cache da `CatalogImageLoader`).
/// Senza rete resta la sagoma, come nel Garage.
@MainActor
private enum OnboardingSamples {
    static let bigCardWidth: CGFloat = 230
    static let smallCardWidth: CGFloat = 150
    /// Lato lungo delle immagini: lo stesso che chiedono le carte (piena 800, compatta 400).
    static let bigPixel = 800
    static let smallPixel = 400
    static let statsCard = SpotCard.sample[1]          // Alfa Romeo Giulia Quadrifoglio, Epica
    static let collection = [SpotCard.sample[3], SpotCard.sample[4]]   // Panda Comune, 911 Leggendaria

    /// Auto sulla mappa del quartiere: modelli e rarità diversi, posizione in coordinate 0…1.
    struct MapCar: Identifiable {
        let make: String, model: String, year: Int
        let rarity: Rarity
        let at: UnitPoint
        var id: String { model }
    }
    static let mapCars: [MapCar] = [
        MapCar(make: "Fiat", model: "Panda", year: 2014, rarity: .comune, at: UnitPoint(x: 0.17, y: 0.24)),
        MapCar(make: "Volkswagen", model: "Golf GTI", year: 2019, rarity: .rara, at: UnitPoint(x: 0.76, y: 0.22)),
        MapCar(make: "Lamborghini", model: "Countach", year: 1985, rarity: .leggendaria, at: UnitPoint(x: 0.40, y: 0.55)),
        MapCar(make: "Toyota", model: "Supra", year: 2020, rarity: .epica, at: UnitPoint(x: 0.62, y: 0.74)),
        MapCar(make: "Fiat", model: "500", year: 2010, rarity: .comune, at: UnitPoint(x: 0.86, y: 0.62))
    ]

    /// Scheda del catalogo; `nil` finché il catalogo non è caricato o se il modello manca.
    static func info(_ make: String, _ model: String, _ year: Int) -> CardCatalogInfo? {
        CatalogStore.shared.matcher.flatMap {
            CardCatalogInfo.resolve(make: make, model: model, year: year, matcher: $0)
        }
    }
    static func info(_ card: SpotCard) -> CardCatalogInfo? { info(card.make, card.model, card.year) }

    /// Scheda della Giulia Quadrifoglio (510 CV, 0–100 in 3,9 s, 307 km/h) con l'immagine
    /// del catalogo: i numeri restano quelli della Quadrifoglio, non della Giulia base.
    static var statsCatalog: CardCatalogInfo {
        CardCatalogInfo(
            modelId: "onboarding", name: "Giulia Quadrifoglio", yearStart: 2016, yearEnd: nil,
            image: info(statsCard)?.image, bodyType: .berlina,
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

    /// Scarica le immagini mentre si legge la prima pagina: arrivate alle carte sono già pronte.
    static func prefetch() async {
        // Solo lo snapshot nel bundle: l'aggiornamento remoto lo fa il Garage dopo l'accesso.
        await CatalogStore.shared.loadLocal()
        var jobs: [(CatalogImage?, Int)] = [(info(statsCard)?.image, bigPixel)]
        jobs += collection.map { (info($0)?.image, smallPixel) }
        jobs += mapCars.map { (info($0.make, $0.model, $0.year)?.image, smallPixel) }
        let urls = jobs.compactMap { image, pixel in
            image.flatMap { CatalogStore.shared.imageURL(for: $0) }.map { ($0, pixel) }
        }
        await withTaskGroup(of: Void.self) { group in
            for (url, pixel) in urls {
                group.addTask { _ = await CatalogImageLoader.shared.image(for: url, maxPixel: pixel) }
            }
        }
    }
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
                    SpotCardView(card: card, catalog: OnboardingSamples.info(card), density: .medium, compact: true)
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

// MARK: - Pagina 3 · Quartiere con le auto avvistate

private struct FriendsPage: View {
    var active: Bool
    @State private var appear = false
    var body: some View {
        OnboardingScaffold(
            eyebrow: "Territorio",
            title: "Conquista il quartiere",
            subtitle: "Vedi dove sono stati fatti gli avvistamenti e sfida gli altri spotter sulla mappa."
        ) {
            NeighborhoodMiniMap(appear: appear)
                .accessibilityHidden(true)
        }
        .onChange(of: active, initial: true) { _, now in appear = now }
    }
}

/// Mappa disegnata (non MapKit: niente rete né posizione prima dell'accesso). Colori neutri
/// come la mappa vera: segnaposto con l'auto del catalogo e l'anello di rarità, quartieri grigi;
/// quello conquistato si chiude a fine animazione.
private struct NeighborhoodMiniMap: View {
    var appear: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    /// Fisso come il riquadro: i segnaposto sono decorativi e con Dynamic Type si sovrapporrebbero.
    private let pinSide: CGFloat = 52

    private static let size = CGSize(width: 300, height: 236)
    /// Vie principali e secondarie, polilinee in coordinate 0…1.
    private static let mainStreets: [[UnitPoint]] = [
        [UnitPoint(x: 0, y: 0.42), UnitPoint(x: 0.52, y: 0.38), UnitPoint(x: 1, y: 0.46)],
        [UnitPoint(x: 0.56, y: 0), UnitPoint(x: 0.52, y: 0.38), UnitPoint(x: 0.46, y: 1)]
    ]
    private static let sideStreets: [[UnitPoint]] = [
        [UnitPoint(x: 0, y: 0.12), UnitPoint(x: 1, y: 0.08)],
        [UnitPoint(x: 0, y: 0.80), UnitPoint(x: 1, y: 0.88)],
        [UnitPoint(x: 0.26, y: 0), UnitPoint(x: 0.22, y: 1)],
        [UnitPoint(x: 0.80, y: 0), UnitPoint(x: 0.74, y: 1)],
        [UnitPoint(x: 0.52, y: 0.38), UnitPoint(x: 1, y: 0.18)]
    ]
    /// Quartieri liberi e quello conquistato (attorno alla Countach).
    private static let freeAreas: [[UnitPoint]] = [
        [UnitPoint(x: 0.04, y: 0.05), UnitPoint(x: 0.54, y: 0.05), UnitPoint(x: 0.51, y: 0.33),
         UnitPoint(x: 0.04, y: 0.37)],
        [UnitPoint(x: 0.59, y: 0.05), UnitPoint(x: 0.96, y: 0.05), UnitPoint(x: 0.96, y: 0.40),
         UnitPoint(x: 0.57, y: 0.34)]
    ]
    private static let conquered: [UnitPoint] = [
        UnitPoint(x: 0.08, y: 0.47), UnitPoint(x: 0.50, y: 0.43), UnitPoint(x: 0.56, y: 0.60),
        UnitPoint(x: 0.50, y: 0.95), UnitPoint(x: 0.12, y: 0.92)
    ]

    var body: some View {
        let size = Self.size
        ZStack {
            CSColor.group
            ForEach(Self.sideStreets.indices, id: \.self) { i in
                MapPolyline(points: Self.sideStreets[i]).stroke(CSColor.nested, lineWidth: 5)
            }
            ForEach(Self.mainStreets.indices, id: \.self) { i in
                MapPolyline(points: Self.mainStreets[i])
                    .stroke(CSColor.nested, style: StrokeStyle(lineWidth: 11, lineCap: .round, lineJoin: .round))
            }
            // Quartieri liberi: grigio chiaro come sulla mappa vera.
            ForEach(Self.freeAreas.indices, id: \.self) { i in
                MapPolyline(points: Self.freeAreas[i], closed: true).fill(CSColor.inkTertiary.opacity(0.06))
                MapPolyline(points: Self.freeAreas[i], closed: true)
                    .stroke(CSColor.inkTertiary.opacity(0.55), style: StrokeStyle(lineWidth: 1, dash: [4, 3]))
            }
            // Quartiere conquistato: il confine si disegna dopo i segnaposto, poi si riempie.
            MapPolyline(points: Self.conquered, closed: true)
                .fill(CSColor.ink.opacity(appear ? 0.10 : 0))
                .animation(fade(delay: 0.9), value: appear)
            MapPolyline(points: Self.conquered, closed: true)
                .trim(from: 0, to: appear || reduceMotion ? 1 : 0)
                .stroke(CSColor.ink, style: StrokeStyle(lineWidth: 2, lineJoin: .round))
                .opacity(appear ? 1 : 0)
                .animation(reduceMotion ? fade(delay: 0) : .easeOut(duration: 0.7).delay(0.35), value: appear)

            ForEach(Array(OnboardingSamples.mapCars.enumerated()), id: \.element.id) { i, car in
                pin(car)
                    // Con Reduce Motion solo dissolvenza.
                    .scaleEffect(appear || reduceMotion ? 1 : 0.6, anchor: .bottom)
                    .opacity(appear ? 1 : 0)
                    .animation(
                        reduceMotion ? fade(delay: 0)
                            : .spring(duration: 0.45, bounce: 0).delay(Double(i) * 0.06),
                        value: appear
                    )
                    .position(x: car.at.x * size.width, y: car.at.y * size.height)
            }
        }
        .frame(width: size.width, height: size.height)
        .clipShape(.rect(cornerRadius: CSRadius.card, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: CSRadius.card, style: .continuous)
                .strokeBorder(CSColor.hairline, lineWidth: 1)
        }
    }

    /// Segnaposto come sulla mappa vera: disco neutro, auto del catalogo, anello di rarità.
    private func pin(_ car: OnboardingSamples.MapCar) -> some View {
        let info = OnboardingSamples.info(car.make, car.model, car.year)
        return CatalogImageView(image: info?.image, bodyType: info?.bodyType ?? .berlina,
                                maxPixel: OnboardingSamples.smallPixel, tint: CSColor.inkTertiary)
            .padding(CSSpace.xxs)
            // Riempie il disco: senza, l'immagine caricata si stringe al suo formato e il cerchio la taglia.
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(CSColor.hero)
            .clipShape(.circle)
            .padding(3)
            .background(Circle().fill(car.rarity.color))
            .frame(width: pinSide, height: pinSide)
            .shadow(color: .black.opacity(0.25), radius: 4, y: 2)
    }

    private func fade(delay: Double) -> Animation { .easeOut(duration: 0.3).delay(reduceMotion ? 0 : delay) }
}

/// Spezzata (o poligono chiuso) in coordinate 0…1 del riquadro.
private struct MapPolyline: Shape {
    var points: [UnitPoint]
    var closed = false
    func path(in rect: CGRect) -> Path {
        Path { path in
            path.addLines(points.map { CGPoint(x: rect.minX + $0.x * rect.width, y: rect.minY + $0.y * rect.height) })
            if closed { path.closeSubpath() }
        }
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
