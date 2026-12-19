import SwiftUI

/// Guscio dell'app stile Flighty: UNA mappa a tutto schermo sotto e sopra un pannello
/// di sistema (`.sheet`) che non si chiude mai, con dentro la `TabView` nativa di
/// iOS 26 (tab bar Liquid Glass autentica, in fondo alla card).
///
/// Il pannello nativo dà gratis quello che il vecchio `SheetCard` rifaceva a mano:
/// trascinamento da qualunque punto, passaggio scroll ↔ pannello, molle di sistema,
/// card flottante con angoli concentrici da piccola/media e a tutta larghezza da alta.
struct RootShellView: View {
    /// All'avvio, mentre login e profilo si verificano: guscio visibile ma non toccabile
    /// (niente catture prima di sapere di chi sono).
    var isLocked = false
    @State private var selection: Screen = Self.initialScreen
    @State private var mapHost = MapHost()
    /// Creato nel `.task`: il valore iniziale di `@State` si rivaluta a ogni init del guscio.
    @State private var location: LocationManager?
    /// Pannello aperto dal menu dell'avatar.
    @State private var accountSheet: AccountSheet?
    @State private var showCapture = Self.startsOnCapture
    /// Fonti dei confini, dalla "i" sulla mappa.
    @State private var showSources = false
    @State private var detent: PresentationDetent = Self.mediumDetent
    /// Carte del segnaposto (o gruppo) toccato sulla mappa; vuoto = pannello normale.
    @State private var spotIDs: [UUID] = []
    /// Filtro di rarità della tab Mappa, applicato anche ai segnaposto (nil = tutte).
    @State private var mapRarity: Rarity?
    /// Spot della Community toccati sulla mappa; vuoto = nessuno.
    @State private var communitySpots: [CommunitySpot] = []
    /// Il pannello compare insieme alla mappa, senza scivolare dal basso: mai mappa vuota.
    @State private var panelShown = false
    /// Quando il guscio è comparso: misura quanto resta bloccato in attesa del profilo.
    @State private var appearedAt = Date.now
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @AppStorage(AppAppearance.storageKey) private var appearance = AppAppearance.dark

    /// Piccola: solo titolo + tab bar (come Flighty). Media: metà mappa. Alta: sotto l'isola.
    /// Anche il margine della mappa (logo e Legal di Apple appena sopra il pannello piccolo).
    static let smallHeight: CGFloat = 200
    private static let mediumFraction: CGFloat = 0.5
    private static let smallDetent = PresentationDetent.height(smallHeight)
    private static let mediumDetent = PresentationDetent.fraction(mediumFraction)

    enum AccountSheet: String, Identifiable {
        case profile, settings
        var id: String { rawValue }
    }

    /// Visita di schermata per le dashboard: nomi enumerati e statici.
    private static func trackScreen(_ name: String) {
        AppServices.errors.metric(count: "screen.view", attributes: ["screen": .string(name)])
    }

    /// Altezza del pannello per le dashboard: small | medium | large.
    private static func detentName(_ detent: PresentationDetent) -> String {
        if detent == smallDetent { return "small" }
        if detent == mediumDetent { return "medium" }
        return "large"
    }

    enum Screen: Hashable {
        case today, collection, capture, territory

        /// Nome stabile per le statistiche.
        var analyticsName: String {
            switch self {
            case .today: "today"
            case .collection: "collection"
            case .capture: "capture"
            case .territory: "map"
            }
        }
    }

    var body: some View {
        // La mappa sta alla radice: niente container UIKit della TabView sopra,
        // quindi riceve tutti i tocchi fuori dal pannello.
        MapSlot(host: mapHost, isActive: true)
            .ignoresSafeArea()
            // Tab Mappa: filtro di rarità e fonti dei confini, a sinistra del pulsante posizione
            // (UIKit, in `MapBackground`), che resta libero.
            .overlay(alignment: .top) {
                if selection == .territory, spotIDs.isEmpty, communitySpots.isEmpty {
                    HStack(spacing: CSSpace.sm) {
                        MapRarityMenu(rarity: $mapRarity)
                        Spacer(minLength: 0)
                        Button { showSources = true } label: {
                            Image(systemName: "info")
                                .font(CSFont.body(16).weight(.semibold))
                                .foregroundStyle(CSColor.ink)
                                .frame(width: CSSize.minTap, height: CSSize.minTap)
                                .glassEffect(.regular.interactive(), in: .circle)
                                .contentShape(.circle)
                        }
                        .buttonStyle(CSPressStyle())
                        .accessibilityLabel("Fonti dei dati")
                    }
                    .padding(.leading, CSSpace.lg)
                    .padding(.trailing, CSSpace.lg + CSSize.minTap + CSSpace.sm)
                    .padding(.top, CSSpace.xs)
                }
            }
            .background { MapPinsFeed(host: mapHost, rarity: mapRarity) }
            #if DEBUG
            .background { DebugMapPinSeeder() }
            #endif
            .task {
                let manager = LocationManager()
                location = manager
                manager.request()
            }
            // Pro, consenso annunci e tracciamento solo a guscio sbloccato (non sopra l'attesa del
            // profilo). Poi, a chi non è Pro, il paywall a ogni apertura (come Flighty).
            .task(id: isLocked) {
                guard !isLocked else { return }
                if AppServices.auth.state.userId != nil, let backend = SupabaseBackend.shared {
                    mapHost.showNeighborhoods(from: SupabaseNeighborhoodService(client: backend.client))
                }
                await AppServices.pro.start()
                // Pro: niente annunci, quindi niente consenso annunci né richiesta di tracciamento.
                guard !AppServices.pro.isPro else { return }
                await AppServices.ads.start()
                try? await Task.sleep(for: .seconds(1))
                guard !Task.isCancelled else { return }
                AppServices.pro.presentPaywall(source: "launch")
            }
            .onAppear {
                var instant = Transaction()
                instant.disablesAnimations = true
                withTransaction(instant) { panelShown = true }
                let selection = $spotIDs
                let community = $communitySpots
                mapHost.onCommunitySelection = { spots in
                    withAnimation(Self.spotAnimation(reduceMotion: UIAccessibility.isReduceMotionEnabled)) {
                        community.wrappedValue = spots
                    }
                }
                mapHost.onSelectionChange = { ids in
                    if !ids.isEmpty { AppServices.analytics.track(.mapPinTapped(clusterSize: ids.count)) }
                    withAnimation(Self.spotAnimation(reduceMotion: UIAccessibility.isReduceMotionEnabled)) {
                        selection.wrappedValue = ids
                    }
                }
            }
            .sheet(isPresented: $panelShown) { panel }
    }

    // MARK: - Pannello

    private var panel: some View {
        TabView(selection: tabSelection) {
            Tab("Oggi", systemImage: "sun.max.fill", value: .today) {
                TodayView().background(CSColor.panel)
                    .coversUnderTabBar(isSmall)
            }
            Tab("Garage", systemImage: "car.fill", value: .collection) {
                CollectionView(onCapture: { showCapture = true }).background(CSColor.panel)
                    .coversUnderTabBar(isSmall)
            }
            Tab("Mappa", systemImage: "map.fill", value: .territory) {
                TerritoryView(host: mapHost, rarity: $mapRarity, onCapture: { showCapture = true })
                    .background(CSColor.panel)
                    .coversUnderTabBar(isSmall)
            }
            // Il cerchio camera a destra è una tab vera (la cronologia degli scatti); toccarla
            // apre anche la fotocamera a tutto schermo, che non sta in un pannello ridimensionabile.
            Tab("Cattura", systemImage: "camera.viewfinder", value: .capture, role: .search) {
                CaptureHistoryView(onShoot: { showCapture = true }, isCameraPresented: showCapture)
                    .background(CSColor.panel)
                    .coversUnderTabBar(isSmall)
            }
        }
        .tabBarMinimizeBehavior(.onScrollDown)
        .tint(CSColor.accent)
        .disabled(isLocked)
        .onChange(of: isLocked) { _, locked in
            guard !locked else { return }
            AppServices.errors.metric(distribution: "startup.locked_ms",
                                      value: Date.now.timeIntervalSince(appearedAt) * 1000, unit: .millisecond)
        }
        .overlay {
            if !spotIDs.isEmpty {
                MapSpotPanel(ids: spotIDs, onClose: closeSpot, onOpenDetail: { detent = .large })
                    .id(spotIDs)
                    .transition(.opacity)
            } else if !communitySpots.isEmpty {
                CommunitySpotPanel(spots: communitySpots, onClose: closeSpot)
                    .id(communitySpots.map(\.id))
                    .transition(.opacity)
            }
        }
        .onChange(of: communitySpots.isEmpty) { _, empty in
            if !empty, detent != Self.mediumDetent { detent = Self.mediumDetent }
        }
        .onChange(of: spotIDs) { old, new in
            // Lo spot si apre a metà: da piccolo non si leggerebbe, da alto (scelto
            // dall'elenco della tab Mappa) coprirebbe la mappa appena inquadrata.
            if old.isEmpty, !new.isEmpty, detent != Self.mediumDetent { detent = Self.mediumDetent }
        }
        .environment(\.openProfile, AccountAction { accountSheet = .profile })
        .environment(\.openSettings, AccountAction { accountSheet = .settings })
        .onChange(of: selection, initial: true) { _, screen in
            Self.trackTab(screen)
        }
        // In Mappa la mappa è lo schermo: pannello basso, l'elenco a un tiro. Uscendo torna a metà.
        .onChange(of: selection) { old, new in
            if new == .territory, spotIDs.isEmpty, detent == Self.mediumDetent {
                detent = Self.smallDetent
            } else if old == .territory, detent == Self.smallDetent {
                detent = Self.mediumDetent
            }
        }
        .presentationDetents([Self.smallDetent, Self.mediumDetent, .large], selection: $detent)
        .onChange(of: detent) { _, new in
            AppServices.errors.metric(count: "panel.detent", attributes: ["detent": .string(Self.detentName(new))])
            AppServices.analytics.track(.panelDetentChanged(detent: Self.detentName(new)))
        }
        // La mappa centra "La mia posizione" e le inquadrature sopra il pannello.
        .onChange(of: detent, initial: true) { _, new in
            mapHost.setPanel(new == Self.smallDetent ? .height(Self.smallHeight)
                             : new == Self.mediumDetent ? .fraction(Self.mediumFraction) : .full)
        }
        // La mappa resta interattiva a ogni altezza; il pannello non si chiude mai.
        .presentationBackgroundInteraction(.enabled)
        .interactiveDismissDisabled()
        // Trascinando sul contenuto il pannello prima si ridimensiona, poi scorre.
        .presentationContentInteraction(.resizes)
        .presentationBackground(CSColor.panel)
        .presentationDragIndicator(.visible)
        // Lo schema va dichiarato dentro ogni presentazione: quello della radice non ci arriva.
        .preferredColorScheme(appearance.colorScheme)
        .onChange(of: accountSheet) { _, sheet in
            guard let sheet else { return }
            Self.trackScreen(sheet.rawValue)
            switch sheet {
            case .profile: AppServices.analytics.track(.profileOpened)
            case .settings: AppServices.analytics.track(.settingsOpened)
            }
        }
        .sheet(item: $accountSheet) { sheet in
            Group {
                switch sheet {
                case .profile:
                    ZStack {
                        CSColor.base.ignoresSafeArea()
                        ProfileView()
                    }
                case .settings:
                    SettingsView()
                }
            }
            .presentationDragIndicator(.visible)
            .preferredColorScheme(appearance.colorScheme)
        }
        .sheet(isPresented: $showSources) {
            NavigationStack {
                DataSourcesView()
                    .toolbar {
                        ToolbarItem(placement: .topBarTrailing) {
                            Button { showSources = false } label: { Image(systemName: "xmark") }
                                .accessibilityLabel("Chiudi")
                        }
                    }
            }
            .tint(CSColor.accent)
            .presentationDetents([.medium, .large])
            .presentationDragIndicator(.visible)
            .preferredColorScheme(appearance.colorScheme)
        }
        .fullScreenCover(isPresented: $showCapture) {
            // La camera resta scura in entrambi i temi.
            CaptureView()
                .preferredColorScheme(.dark)
        }
        .levelUpCelebration(paused: showCapture || accountSheet != nil || isLocked)
    }

    /// Pannello piccolo: il contenuto sotto la tab bar non deve trasparire dal vetro.
    private var isSmall: Bool { detent == Self.smallDetent }

    private func closeSpot() {
        withAnimation(Self.spotAnimation(reduceMotion: reduceMotion)) {
            spotIDs = []
            communitySpots = []
        }
        mapHost.deselectAll()
    }

    /// Comparsa del pannello del segnaposto: dissolvenza breve, senza rimbalzo (solo feedback).
    private static func spotAnimation(reduceMotion: Bool) -> Animation {
        reduceMotion ? .easeOut(duration: 0.15) : .spring(duration: 0.3, bounce: 0)
    }

    /// Anche la tab Cattura viene selezionata davvero (la TabView UIKit ci resta comunque):
    /// mostra la cronologia, e il tocco apre in più la fotocamera. Chiudendola si resta lì.
    /// Il setter scatta anche se si tocca la tab già selezionata, così la camera si riapre.
    private var tabSelection: Binding<Screen> {
        Binding {
            selection
        } set: { screen in
            selection = screen
            if screen == .capture { showCapture = true }
        }
    }

    private static func trackTab(_ screen: Screen) {
        AppServices.analytics.track(.tabViewed(name: screen.analyticsName))
        trackScreen(screen.analyticsName)
    }

    // MARK: - Debug

    /// `-startTab` continua a funzionare per gli screenshot.
    private static var initialScreen: Screen {
        switch UserDefaults.standard.string(forKey: "startTab") {
        case "collection": return .collection
        case "map", "territory": return .territory
        case "capture": return .capture
        default: return .today
        }
    }

    /// `-startTab capture` apre subito la cattura a tutto schermo (sulla tab Cattura).
    private static var startsOnCapture: Bool {
        UserDefaults.standard.string(forKey: "startTab") == "capture"
    }
}

#Preview {
    RootShellView()
        .preferredColorScheme(.dark)
        .modelContainer(for: [StoredCard.self, PlayerProfile.self], inMemory: true)
}

private extension View {
    /// Col pannello piccolo copre col fondo del pannello la fascia della tab bar: sotto il vetro,
    /// e fra la barra e il bordo, spuntava la scheda sottostante. Alle altre altezze nulla cambia.
    func coversUnderTabBar(_ covered: Bool) -> some View {
        overlay(alignment: .bottom) {
            if covered {
                GeometryReader { proxy in
                    let inset = proxy.safeAreaInsets.bottom
                    // Fascia misurata dal bordo del pannello, che sia o no già area sicura.
                    CSColor.panel
                        .frame(height: max(tabBarCover, inset))
                        .frame(maxHeight: .infinity, alignment: .bottom)
                        .offset(y: inset)
                }
                .allowsHitTesting(false)
                .accessibilityHidden(true)
            }
        }
    }
}

/// Dal bordo del pannello alla cima della tab bar (misurata sul simulatore, iPhone 17 Pro):
/// meno di `CSSize.tabBarHeight`, che taglierebbe il selettore della tab Mappa sopra la barra.
private let tabBarCover: CGFloat = 80
