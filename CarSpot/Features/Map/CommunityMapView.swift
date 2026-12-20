import SwiftUI
import MapKit

/// Parte Community della tab Mappa: carica gli spot degli altri nel riquadro visibile
/// (posizioni al centro di celle di ~50 m), i riepiloghi dei quartieri e l'opt-in per
/// condividere i propri. Nessuna coordinata va nei log o nelle statistiche.
struct CommunityMapView: View {
    let host: MapHost
    let rarity: Rarity?
    /// Quartieri dei propri spot: si chiedono anche quelli, oltre a quelli in vista.
    let ownAreas: [String]

    @Environment(SyncService.self) private var sync: SyncService?
    @AppStorage(CommunitySharing.enabledKey(for: AppServices.auth.state.userId)) private var sharing = false
    @State private var bounds: Bounds?
    @State private var spots: [CommunitySpot] = []
    @State private var areas: [CommunityArea] = []
    @State private var hotspots: [CommunityHotspot] = []
    @State private var state: LoadState = .loading
    /// "Riprova" dopo un errore: stesso riquadro, nuova richiesta.
    @State private var reloads = 0

    /// Lato massimo del riquadro (gradi), uguale al limite del server.
    nonisolated private static let maxSpan = 0.5
    private static let areaLimit = 20
    /// Lato di una zona calda in metri (il server lo tiene fra 150 e 1000). Unico punto da cambiare.
    static let hotspotMeters: Double = 250
    private static let hotspotRows = 5

    private enum LoadState: Equatable { case loading, loaded, tooWide, unavailable }

    /// Riquadro visibile; `Equatable` per ricaricare solo quando cambia.
    private struct Bounds: Equatable {
        let minLat, minLon, maxLat, maxLon: Double

        /// Arrotondato alla griglia di ~5 km: la mappa parte centrata sull'utente, il riquadro
        /// esatto al server ne rivelerebbe la posizione.
        init(_ region: MKCoordinateRegion) {
            let box = MapBox(region).snapped
            (minLat, minLon, maxLat, maxLon) = (box.minLat, box.minLon, box.maxLat, box.maxLon)
        }

        var isTooWide: Bool { maxLat - minLat > CommunityMapView.maxSpan || maxLon - minLon > CommunityMapView.maxSpan }
    }

    private var filtered: [CommunitySpot] {
        guard let rarity else { return spots }
        return spots.filter { $0.rarity == rarity.rawValue }
    }

    /// Prima i propri quartieri, poi quelli degli spot in vista (al massimo 20 nomi).
    private var areaNames: [String] {
        var seen = Set<String>()
        return (ownAreas + spots.compactMap(\.spottedArea))
            .filter { !$0.isEmpty && seen.insert($0.lowercased()).inserted }
            .prefix(Self.areaLimit)
            .map { $0 }
    }

    /// Qualcosa da mostrare nel riquadro (spot col filtro o zone calde).
    private var hasData: Bool { state == .loaded && (!filtered.isEmpty || !hotspots.isEmpty) }

    var body: some View {
        VStack(alignment: .leading, spacing: CSSpace.lg) {
            // Senza dati l'invito a condividere è l'azione principale; con i dati va in fondo.
            if !sharing && !hasData { sharingInvite }
            switch state {
            case .loading:
                KPIStripSkeleton().skeletonLoading()
            case .loaded where hasData:
                summary
            default:
                emptyState
            }
            if state == .loaded && !hotspots.isEmpty { hotspotsSection }
            if !areas.isEmpty { areasSection }
            if sharing {
                sharingActive
            } else if hasData {
                sharingInvite
            }
            Label("Niente nomi utente né foto: solo modello, rarità e un punto approssimato.",
                  systemImage: "lock.fill")
                .font(CSFont.caption(12))
                .foregroundStyle(CSColor.inkSecondary)
                .padding(.horizontal, CSSpace.xxs)
        }
        .onAppear {
            host.onRegionChange = { region in bounds = Bounds(region) }
            bounds = Bounds(host.visibleRegion)
        }
        .onDisappear { host.onRegionChange = nil }
        // Si aspetta che la mappa si fermi: un gesto non fa partire una richiesta per frame.
        .task(id: bounds) {
            guard let bounds else { return }
            try? await Task.sleep(for: .milliseconds(500))
            guard !Task.isCancelled else { return }
            await load(bounds)
        }
        .task(id: reloads) {
            guard reloads > 0, let bounds else { return }
            state = .loading
            await load(bounds)
        }
        .task(id: areaNames) {
            guard !areaNames.isEmpty, let result = await sync?.communityAreas(areaNames) else { return }
            areas = result.sorted { $0.cars > $1.cars }
        }
        .onChange(of: rarity) { host.apply(community: filtered) }
    }

    private func load(_ bounds: Bounds) async {
        guard !bounds.isTooWide else {
            state = .tooWide
            spots = []
            hotspots = []
            host.apply(community: [])
            host.apply(hotspots: [], zoneMeters: Self.hotspotMeters)
            return
        }
        guard let sync else {
            state = .unavailable
            return
        }
        async let spotsResult = sync.communitySpots(
            minLat: bounds.minLat, minLon: bounds.minLon, maxLat: bounds.maxLat, maxLon: bounds.maxLon)
        async let hotspotsResult = sync.communityHotspots(
            minLat: bounds.minLat, minLon: bounds.minLon, maxLat: bounds.maxLat, maxLon: bounds.maxLon,
            zoneMeters: Int(Self.hotspotMeters))
        guard let result = await spotsResult else {
            state = .unavailable
            return
        }
        spots = result
        hotspots = await hotspotsResult ?? []
        state = .loaded
        host.apply(community: filtered)
        host.apply(hotspots: hotspots, zoneMeters: Self.hotspotMeters)
    }

    // MARK: Blocchi

    private var sharingBinding: Binding<Bool> {
        Binding(get: { sharing }, set: { setSharing($0) })
    }

    private func setSharing(_ on: Bool) {
        // Accendere solo dai 14 anni (ADR 0003); spegnere sempre.
        guard !on || AgeGate.canJoinCommunity(birthYear: AgeGate.storedBirthYear) else { return }
        if let sync { Task { await sync.setCommunitySharing(on) } } else { CommunitySharing.setEnabled(on, userId: AppServices.auth.state.userId) }
        sharing = on
        AppServices.analytics.track(.settingChanged(setting: "community_sharing", value: on ? "on" : "off", origin: "map"))
    }

    /// Invito a condividere: anteprima di come appaiono spot e zone calde, poi un'azione sola.
    private var sharingInvite: some View {
        Surface(.hero) {
            VStack(alignment: .leading, spacing: CSSpace.md) {
                CommunityPreview()
                VStack(alignment: .leading, spacing: CSSpace.xs) {
                    Text("Metti i tuoi spot sulla mappa")
                        .font(CSFont.title(20)).foregroundStyle(CSColor.ink)
                        .accessibilityAddTraits(.isHeader)
                    Text("Gli altri vedono le auto che catturi da ora in poi, in un punto approssimato a circa \(Int(CommunityCell.sizeMeters)) m, e insieme nascono le zone calde. Il punto esatto resta sul tuo iPhone.")
                        .font(CSFont.body(15)).foregroundStyle(CSColor.inkSecondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                if AgeGate.canJoinCommunity(birthYear: AgeGate.storedBirthYear) {
                    PrimaryButton(title: "Attiva la condivisione", icon: "person.2.fill") { setSharing(true) }
                } else {
                    Text("La Community è dai 14 anni in su.")
                        .font(CSFont.caption(13)).foregroundStyle(CSColor.inkSecondary)
                }
            }
        }
    }

    /// Condivisione già attiva: una riga, con l'interruttore per spegnerla.
    private var sharingActive: some View {
        Surface(.group) {
            Toggle(isOn: sharingBinding) {
                VStack(alignment: .leading, spacing: CSSpace.xxs) {
                    Text("Condividi i tuoi spot")
                        .font(CSFont.title(15)).foregroundStyle(CSColor.ink)
                    Text("Le tue nuove catture compaiono qui a circa \(Int(CommunityCell.sizeMeters)) m dal punto vero.")
                        .font(CSFont.caption(12)).foregroundStyle(CSColor.inkSecondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            .tint(CSColor.accent)
        }
    }

    /// Numeri del riquadro visibile.
    private var summary: some View {
        let rare = filtered.filter { (Rarity(rawValue: $0.rarity) ?? .comune).rank >= Rarity.rara.rank }.count
        return KPIStrip([
            .init("Spot qui", value: filtered.count.formatted(.number.locale(.app))),
            .init("Da Rara in su", value: rare.formatted(.number.locale(.app))),
            .init("Zone calde", value: hotspots.count.formatted(.number.locale(.app))),
        ])
    }

    /// Un solo blocco per gli stati vuoti: icona, frase, un'azione.
    @ViewBuilder private var emptyState: some View {
        switch state {
        case .tooWide:
            emptyBlock(icon: "plus.magnifyingglass", title: Text("Avvicinati alla mappa"),
                       message: Text("Gli spot della Community si caricano quando guardi una città o un quartiere.")) {
                locateButton
            }
        case .unavailable:
            emptyBlock(icon: "wifi.slash", title: Text("Community non raggiungibile"),
                       message: Text("Serve la connessione e un account. Riprova tra poco.")) {
                GhostButton(title: "Riprova", icon: "arrow.clockwise") { reloads += 1 }
            }
        default:
            emptyBlock(icon: "car.2.fill",
                       title: rarity.map { Text("Nessuno spot \($0.localizedName) qui") } ?? Text("Ancora nessuno qui"),
                       message: Text("Nessuno ha condiviso auto in quest'area negli ultimi 60 giorni. Sposta la mappa o fai tu il primo spot.")) {
                locateButton
            }
        }
    }

    @ViewBuilder private var locateButton: some View {
        if host.hasUserLocation {
            GhostButton(title: "Vai alla mia posizione", icon: "location.fill") { host.centerOnUser() }
        }
    }

    private func emptyBlock<Action: View>(icon: String, title: Text, message: Text,
                                          @ViewBuilder action: () -> Action) -> some View {
        Surface(.group) {
            VStack(spacing: CSSpace.md) {
                Image(systemName: icon)
                    .font(CSFont.title(22))
                    .foregroundStyle(CSColor.accent)
                    .frame(width: 56, height: 56)
                    .background(Circle().fill(CSColor.nested))
                    .accessibilityHidden(true)
                VStack(spacing: CSSpace.xs) {
                    title
                        .font(CSFont.title(18)).foregroundStyle(CSColor.ink)
                        .accessibilityAddTraits(.isHeader)
                    message
                        .font(CSFont.body(15)).foregroundStyle(CSColor.inkSecondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                action()
            }
            .multilineTextAlignment(.center)
            .frame(maxWidth: .infinity)
            .padding(.vertical, CSSpace.xs)
        }
    }

    /// Le zone più calde in vista: tocco = la mappa ci si sposta sopra.
    private var hotspotsSection: some View {
        VStack(alignment: .leading, spacing: CSSpace.sm) {
            Text("Zone calde").eyebrow()
                .padding(.horizontal, CSSpace.xxs)
                .accessibilityAddTraits(.isHeader)
            Surface(.group, padding: nil) {
                VStack(spacing: 0) {
                    ForEach(Array(hotspots.prefix(Self.hotspotRows).enumerated()), id: \.element.id) { index, hotspot in
                        if index > 0 { SurfaceDivider(inset: CSSpace.md + 44 + CSSpace.sm) }
                        hotspotRow(hotspot)
                    }
                }
            }
            Text("Il cerchio ha il colore della rarità più alta vista lì: più è pieno, più la zona è calda.")
                .font(CSFont.caption(12)).foregroundStyle(CSColor.inkSecondary)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.horizontal, CSSpace.xxs)
        }
    }

    private func hotspotRow(_ hotspot: CommunityHotspot) -> some View {
        let top = Rarity(rawValue: hotspot.topRarity) ?? .comune
        let name = hotspot.area ?? String(localized: "Zona calda")
        return Button { host.show(hotspot: hotspot, zoneMeters: Self.hotspotMeters) } label: {
            HStack(spacing: CSSpace.sm) {
                Image(systemName: "flame.fill")
                    .font(CSFont.body(16))
                    .foregroundStyle(top.inkColor)
                    .frame(width: 44, height: 44)
                    .background(Circle().fill(CSColor.nested))
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: CSSpace.xxs) {
                    Text(verbatim: name)
                        .font(CSFont.title(15)).foregroundStyle(CSColor.ink)
                        .lineLimit(2)
                    Text("\(hotspot.cars) auto · \(hotspot.rareCars) da Rara in su · \(hotspot.spotters) spotter")
                        .font(CSFont.caption(12)).monospacedDigit().foregroundStyle(CSColor.inkSecondary)
                        .lineLimit(2)
                }
                Spacer(minLength: CSSpace.xs)
                Text(top.displayName)
                    .font(CSFont.caption(12).weight(.bold))
                    .foregroundStyle(top.inkColor)
            }
            .padding(.horizontal, CSSpace.md)
            .padding(.vertical, CSSpace.sm)
            .frame(maxWidth: .infinity, minHeight: CSSize.minTap, alignment: .leading)
            .contentShape(Rectangle())
        }
        .buttonStyle(CSPressStyle())
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Zona calda \(name): \(hotspot.cars) auto, \(hotspot.rareCars) da Rara in su, \(hotspot.spotters) spotter, la più rara \(top.localizedName)")
        .accessibilityHint("Mostra la zona sulla mappa")
        .accessibilityAddTraits(.isButton)
    }

    @ViewBuilder private var areasSection: some View {
        VStack(alignment: .leading, spacing: CSSpace.sm) {
            Text("Quartieri").eyebrow()
                .padding(.horizontal, CSSpace.xxs)
                .accessibilityAddTraits(.isHeader)
            Surface(.group, padding: nil) {
                VStack(spacing: 0) {
                    ForEach(Array(areas.enumerated()), id: \.element.id) { index, area in
                        if index > 0 { SurfaceDivider(inset: CSSpace.md) }
                        areaRow(area)
                    }
                }
            }
        }
    }

    private func areaRow(_ area: CommunityArea) -> some View {
        let rarest = Rarity(rawValue: area.rarest) ?? .comune
        let recent = (area.recent ?? []).map { "\($0.make) \($0.model)" }.joined(separator: ", ")
        return VStack(alignment: .leading, spacing: CSSpace.xxs) {
            HStack(spacing: CSSpace.sm) {
                Text(verbatim: area.area)
                    .font(CSFont.title(15)).foregroundStyle(CSColor.ink)
                    .lineLimit(2)
                Spacer(minLength: CSSpace.xs)
                Circle().fill(rarest.color)
                    .frame(width: CSSize.statusDot, height: CSSize.statusDot)
                Text(rarest.displayName)
                    .font(CSFont.caption(12).weight(.bold))
                    .foregroundStyle(rarest.inkColor)
            }
            Text("\(area.cars) auto · \(area.spotters) spotter")
                .font(CSFont.caption(12)).monospacedDigit().foregroundStyle(CSColor.inkSecondary)
            if !recent.isEmpty {
                Text("Ultime: \(recent)")
                    .font(CSFont.caption(12)).foregroundStyle(CSColor.inkSecondary)
                    .lineLimit(2)
            }
        }
        .padding(CSSpace.md)
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(area.area), \(area.cars) auto, \(area.spotters) spotter, la più rara \(rarest.localizedName)")
        .accessibilityValue(recent.isEmpty ? "" : String(localized: "Ultime: \(recent)"))
    }
}

/// Anteprima disegnata (non dati veri, ed è scritto): una mappa stilizzata con tre
/// segnaposto e una zona calda, con la stessa resa della mappa vera.
private struct CommunityPreview: View {
    @ScaledMetric(relativeTo: .body) private var height: CGFloat = 132

    private static let pins: [(id: UUID, rarity: Rarity, x: CGFloat, y: CGFloat)] = [
        (UUID(), .rara, 0.22, 0.34), (UUID(), .leggendaria, 0.64, 0.42), (UUID(), .comune, 0.78, 0.7),
    ]

    var body: some View {
        GeometryReader { proxy in
            let size = proxy.size
            ZStack(alignment: .topLeading) {
                Canvas { context, size in
                    var roads = Path()
                    roads.move(to: CGPoint(x: 0, y: size.height * 0.62))
                    roads.addLine(to: CGPoint(x: size.width, y: size.height * 0.5))
                    roads.move(to: CGPoint(x: size.width * 0.34, y: 0))
                    roads.addLine(to: CGPoint(x: size.width * 0.42, y: size.height))
                    roads.move(to: CGPoint(x: size.width * 0.74, y: 0))
                    roads.addLine(to: CGPoint(x: size.width * 0.68, y: size.height))
                    context.stroke(roads, with: .color(CSColor.hero), lineWidth: 7)
                }
                // Zona calda: stesso velo piatto dei cerchi sulla mappa.
                Circle()
                    .fill(Rarity.leggendaria.color.opacity(0.2))
                    .overlay(Circle().stroke(Rarity.leggendaria.color.opacity(0.7), lineWidth: 1.5))
                    .frame(width: size.height * 0.8, height: size.height * 0.8)
                    .position(x: size.width * 0.66, y: size.height * 0.48)
                ForEach(Self.pins, id: \.id) { pin in
                    PinThumbnail(id: pin.id, rarity: pin.rarity, thumbnails: nil, side: 30)
                        .position(x: size.width * pin.x, y: size.height * pin.y)
                }
                Text("Anteprima")
                    .font(CSFont.micro)
                    .foregroundStyle(CSColor.inkSecondary)
                    .padding(.horizontal, CSSpace.xs)
                    .padding(.vertical, CSSpace.xxs)
                    .background(Capsule().fill(CSColor.hero))
                    .padding(CSSpace.sm)
            }
        }
        .frame(height: height)
        .background(CSColor.nested)
        .clipShape(RoundedRectangle(cornerRadius: CSRadius.sm, style: .continuous))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Anteprima: segnaposto delle auto e una zona calda sulla mappa")
    }
}

/// Pannello degli spot della Community toccati sulla mappa (uno o un gruppo nella stessa cella).
struct CommunitySpotPanel: View {
    let spots: [CommunitySpot]
    var onClose: () -> Void

    @AccessibilityFocusState private var titleFocused: Bool

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: CSSpace.md) {
                HStack {
                    Text("Spot della Community").eyebrow()
                        .accessibilityAddTraits(.isHeader)
                        .accessibilityFocused($titleFocused)
                    Spacer()
                    Button(action: onClose) {
                        Image(systemName: "xmark")
                            .font(CSFont.title(15))
                            .foregroundStyle(CSColor.ink)
                            .frame(width: CSSize.minTap, height: CSSize.minTap)
                            .glassEffect(.regular, in: .circle)
                            .contentShape(.circle)
                    }
                    .buttonStyle(CSPressStyle())
                    .accessibilityLabel("Chiudi")
                }
                Surface(.group, padding: nil) {
                    LazyVStack(spacing: 0) {
                        ForEach(Array(spots.enumerated()), id: \.element.id) { index, spot in
                            if index > 0 { SurfaceDivider(inset: CSSpace.md + 44 + CSSpace.sm) }
                            row(spot)
                        }
                    }
                }
                Text("Posizione approssimata a circa \(Int(CommunityCell.sizeMeters)) m.")
                    .font(CSFont.caption(12)).foregroundStyle(CSColor.inkSecondary)
                    .padding(.horizontal, CSSpace.xxs)
            }
            .padding(.horizontal, CSSpace.lg)
            .padding(.top, CSSpace.lg)
            .padding(.bottom, CSSpace.xl)
        }
        .scrollIndicators(.hidden)
        .background(CSColor.panel)
        .accessibilityAddTraits(.isModal)
        .accessibilityAction(.escape, onClose)
        .task { titleFocused = true }
    }

    private func row(_ spot: CommunitySpot) -> some View {
        let rarity = Rarity(rawValue: spot.rarity) ?? .comune
        let detail = [spot.spottedArea ?? "", Self.dayText(spot.spottedOn)].filter { !$0.isEmpty }.joined(separator: " · ")
        return HStack(spacing: CSSpace.sm) {
            PinThumbnail(id: spot.id, rarity: rarity, thumbnails: nil)
            VStack(alignment: .leading, spacing: CSSpace.xxs) {
                Text(verbatim: spot.make)
                    .font(CSFont.caption(12)).foregroundStyle(CSColor.inkSecondary).lineLimit(1)
                Text(verbatim: spot.model)
                    .font(CSFont.title(15)).foregroundStyle(CSColor.ink).lineLimit(1)
                Text(verbatim: detail)
                    .font(CSFont.caption(12)).foregroundStyle(CSColor.inkSecondary).lineLimit(1)
            }
            Spacer(minLength: CSSpace.xs)
            Text(rarity.displayName)
                .font(CSFont.caption(12).weight(.bold))
                .foregroundStyle(rarity.inkColor)
        }
        .padding(.horizontal, CSSpace.md)
        .padding(.vertical, CSSpace.sm)
        .frame(maxWidth: .infinity, minHeight: CSSize.minTap, alignment: .leading)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(spot.make) \(spot.model), rarità \(rarity.localizedName), \(detail)")
    }

    /// "yyyy-MM-dd" → "9 nov".
    private static func dayText(_ day: String) -> String {
        guard let date = try? Date(day, strategy: .iso8601.year().month().day()) else { return "" }
        // Giorno senza ora, in UTC come lo manda il server: niente slittamenti di fuso.
        var style = Date.FormatStyle.dateTime.day().month(.abbreviated).locale(.app)
        style.timeZone = .gmt
        return date.formatted(style)
    }
}
