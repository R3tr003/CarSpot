import SwiftUI
import SwiftData

/// Tab Mappa: i tuoi spot veri (solo carte scattate su questo telefono, con la posizione
/// esatta che resta qui). Filtro di rarità condiviso con i segnaposto, lo spot più raro,
/// i recenti e i quartieri; toccare una voce inquadra la mappa e apre il pannello dello spot.
struct TerritoryView: View {
    let host: MapHost
    @Binding var rarity: Rarity?
    var onCapture: () -> Void

    @Query private var spots: [StoredCard]
    @State private var mode: Mode = .mine

    private enum Mode: Hashable { case mine, community }

    private static let recentLimit = 5

    init(host: MapHost, rarity: Binding<Rarity?>, onCapture: @escaping () -> Void) {
        self.host = host
        _rarity = rarity
        self.onCapture = onCapture
        var descriptor = FetchDescriptor<StoredCard>(
            predicate: #Predicate { $0.latitude != nil && $0.longitude != nil && !$0.isRepeat },
            sortBy: [SortDescriptor(\.capturedAt, order: .reverse)])
        // La foto (file esterno) non si carica: le miniature passano da `PinThumbnails`.
        descriptor.propertiesToFetch = [
            \.id, \.make, \.model, \.rarityRaw, \.spottedArea, \.capturedAt, \.latitude, \.longitude, \.isRepeat,
        ]
        _spots = Query(descriptor)
    }

    /// Gli spot col filtro applicato, dal più recente.
    private var visible: [StoredCard] {
        guard let rarity else { return spots }
        return spots.filter { $0.rarity == rarity }
    }

    var body: some View {
        let visible = visible
        ScrollView {
            VStack(alignment: .leading, spacing: CSSpace.lg) {
                SheetHeader(title: "Mappa")
                Picker("Mostra", selection: $mode) {
                    Text("I miei spot").tag(Mode.mine)
                    Text("Community").tag(Mode.community)
                }
                .pickerStyle(.segmented)
                if mode == .community {
                    filterMenu
                    CommunityMapView(host: host, rarity: rarity, ownAreas: ownAreas)
                } else if spots.isEmpty {
                    emptyMap
                } else {
                    filterMenu
                    if visible.isEmpty {
                        noResults
                    } else {
                        content(visible)
                    }
                    privacyNote
                }
            }
            .padding(CSSpace.lg)
            .padding(.bottom, CSSize.tabBarClearance)
        }
        .scrollIndicators(.hidden)
        .sensoryFeedback(.selection, trigger: mode)
        // La mappa mostra la modalità della tab solo mentre la tab è aperta.
        .onAppear { host.setCommunityMode(mode == .community) }
        .onDisappear { host.setCommunityMode(false) }
        .onChange(of: mode) { _, new in host.setCommunityMode(new == .community) }
    }

    /// I propri quartieri, dal più recente (per i riepiloghi Community).
    private var ownAreas: [String] {
        spots.map(\.spottedArea).filter { !$0.isEmpty }
    }

    @ViewBuilder
    private func content(_ visible: [StoredCard]) -> some View {
        let areas = AreaSummary.group(visible)
        if let top = Rarity.rarest(of: visible.map(\.rarity)),
           let best = visible.first(where: { $0.rarity == top }) {
            rarestHero(best)
        }
        KPIStrip([
            .init("Spot", value: visible.count.formatted(.number.locale(.app))),
            // Etichette corte: in tre colonne una parola lunga ("Neighbourhoods") va a capo spezzata.
            .init("Zone", value: areas.filter { !$0.isUnknown }.count.formatted(.number.locale(.app))),
            .init("Ultimi 7 giorni", value: lastWeekCount(visible).formatted(.number.locale(.app))),
        ])
        section("Recenti") {
            ForEach(Array(visible.prefix(Self.recentLimit).enumerated()), id: \.element.id) { index, card in
                if index > 0 { SurfaceDivider(inset: CSSpace.md + 44 + CSSpace.sm) }
                spotRow(card)
            }
        }
        section("Quartieri") {
            ForEach(Array(areas.enumerated()), id: \.element.id) { index, area in
                if index > 0 { SurfaceDivider(inset: CSSpace.md + 44 + CSSpace.sm) }
                areaRow(area)
            }
        }
    }

    // MARK: Filtro

    private var filterMenu: some View {
        Menu {
            Picker("Rarità", selection: $rarity) {
                Text("Tutte le rarità").tag(Rarity?.none)
                ForEach(Rarity.allCases) { rarity in
                    Text(rarity.displayName).tag(Rarity?.some(rarity))
                }
            }
        } label: {
            HStack(spacing: CSSpace.xs) {
                if let rarity {
                    Circle().fill(rarity.color).frame(width: CSSize.statusDot, height: CSSize.statusDot)
                    Text(rarity.displayName)
                } else {
                    Text("Tutte le rarità")
                }
                Image(systemName: "chevron.down").font(CSFont.micro.weight(.bold))
            }
            .font(CSFont.caption(13))
            .foregroundStyle(CSColor.ink)
            .lineLimit(1)
            .padding(.horizontal, CSSpace.md)
            .frame(minHeight: CSSize.minTap)
            .background(Capsule().fill(CSColor.nested))
            .contentShape(Capsule())
        }
        .sensoryFeedback(.selection, trigger: rarity)
        .accessibilityLabel("Filtro rarità")
        .accessibilityValue(rarity.map { $0.localizedName } ?? String(localized: "Tutte le rarità"))
    }

    // MARK: Blocchi

    /// L'eroe della schermata: lo spot più raro (a parità, il più recente).
    private func rarestHero(_ card: StoredCard) -> some View {
        Button { host.focus(on: [card.id]) } label: {
            Surface(.hero) {
                HStack(spacing: CSSpace.md) {
                    PinThumbnail(id: card.id, rarity: card.rarity, thumbnails: host.thumbnails, side: 64)
                    VStack(alignment: .leading, spacing: CSSpace.xxs) {
                        Text("Il tuo spot più raro").eyebrow()
                        Text(verbatim: "\(card.make) \(card.model)")
                            .font(CSFont.title(18)).foregroundStyle(CSColor.ink)
                            .lineLimit(2)
                        Text(verbatim: Self.placeAndDate(card))
                            .font(CSFont.caption(13)).foregroundStyle(CSColor.inkSecondary)
                            .lineLimit(1)
                    }
                    Spacer(minLength: 0)
                    RarityBadge(rarity: card.rarity, compact: true)
                }
            }
        }
        .buttonStyle(CSPressStyle())
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Il tuo spot più raro: \(card.make) \(card.model), rarità \(card.rarity.localizedName), \(Self.placeAndDate(card))")
        .accessibilityHint("Mostra sulla mappa")
        .accessibilityAddTraits(.isButton)
    }

    private func section<Rows: View>(_ title: LocalizedStringKey, @ViewBuilder rows: () -> Rows) -> some View {
        VStack(alignment: .leading, spacing: CSSpace.sm) {
            Text(title).eyebrow()
                .padding(.horizontal, CSSpace.xxs)
                .accessibilityAddTraits(.isHeader)
            Surface(.group, padding: nil) {
                VStack(spacing: 0) { rows() }
            }
        }
    }

    private func spotRow(_ card: StoredCard) -> some View {
        Button { host.focus(on: [card.id]) } label: {
            HStack(spacing: CSSpace.sm) {
                PinThumbnail(id: card.id, rarity: card.rarity, thumbnails: host.thumbnails)
                VStack(alignment: .leading, spacing: CSSpace.xxs) {
                    // Nomi lunghi ("Mercedes-Benz Classe G") su due righe, non troncati.
                    Text(verbatim: "\(card.make) \(card.model)")
                        .font(CSFont.title(15)).foregroundStyle(CSColor.ink)
                        .lineLimit(2)
                        .fixedSize(horizontal: false, vertical: true)
                    Text(verbatim: Self.placeAndDate(card))
                        .font(CSFont.caption(12)).foregroundStyle(CSColor.inkSecondary)
                        .lineLimit(1)
                }
                Spacer(minLength: CSSpace.xs)
                Text(card.rarity.displayName)
                    .font(CSFont.caption(12).weight(.bold))
                    .foregroundStyle(card.rarity.inkColor)
            }
            .rowFrame()
        }
        .buttonStyle(MapRowStyle())
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(card.make) \(card.model), rarità \(card.rarity.localizedName), \(Self.placeAndDate(card))")
        .accessibilityHint("Mostra sulla mappa")
        .accessibilityAddTraits(.isButton)
    }

    private func areaRow(_ area: AreaSummary) -> some View {
        Button { host.focus(on: area.ids) } label: {
            HStack(spacing: CSSpace.sm) {
                Image(systemName: "mappin.and.ellipse")
                    .font(CSFont.body(16))
                    .foregroundStyle(CSColor.inkSecondary)
                    .frame(width: 44, height: 44)
                    .background(Circle().fill(CSColor.nested))
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: CSSpace.xxs) {
                    Text(verbatim: area.name)
                        .font(CSFont.title(15)).foregroundStyle(CSColor.ink)
                        .lineLimit(2)
                        .fixedSize(horizontal: false, vertical: true)
                    Text("\(area.ids.count) spot · l'ultimo \(Self.dayText(area.latest))")
                        .font(CSFont.caption(12)).monospacedDigit().foregroundStyle(CSColor.inkSecondary)
                        .lineLimit(1)
                }
                Spacer(minLength: CSSpace.xs)
                // Il colore di rarità sta solo sul pallino: è un dato del quartiere, non un'etichetta.
                Circle().fill(area.rarest.color)
                    .frame(width: CSSize.statusDot, height: CSSize.statusDot)
            }
            .rowFrame()
        }
        .buttonStyle(MapRowStyle())
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(area.name), \(area.ids.count) spot, il più raro \(area.rarest.localizedName)")
        .accessibilityHint("Mostra il quartiere sulla mappa")
        .accessibilityAddTraits(.isButton)
    }

    // MARK: Stati

    private var emptyMap: some View {
        Surface(.hero) {
            VStack(alignment: .leading, spacing: CSSpace.md) {
                Image(systemName: "mappin.and.ellipse")
                    .font(CSFont.title(28))
                    .foregroundStyle(CSColor.accent)
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: CSSpace.xs) {
                    Text("La tua mappa è ancora vuota")
                        .font(CSFont.title(20)).foregroundStyle(CSColor.ink)
                        .accessibilityAddTraits(.isHeader)
                    Text("Ogni auto che catturi compare qui, nel punto in cui l'hai vista. Solo tu vedi dove.")
                        .font(CSFont.body(15)).foregroundStyle(CSColor.inkSecondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                PrimaryButton(title: "Cattura un'auto", icon: "camera.viewfinder", action: onCapture)
            }
        }
    }

    @ViewBuilder private var noResults: some View {
        if let rarity {
            Surface(.group) {
                VStack(spacing: CSSpace.md) {
                    Text("Nessuno spot \(rarity.localizedName) sulla mappa")
                        .font(CSFont.title(18)).foregroundStyle(CSColor.ink)
                    GhostButton(title: "Togli il filtro \(rarity.localizedName)") { self.rarity = nil }
                }
                .multilineTextAlignment(.center)
                .frame(maxWidth: .infinity)
            }
        }
    }

    private var privacyNote: some View {
        Label("Solo tu vedi dove hai scattato: la posizione esatta resta su questo iPhone.",
              systemImage: "lock.fill")
            .font(CSFont.caption(12))
            .foregroundStyle(CSColor.inkSecondary)
            .padding(.horizontal, CSSpace.xxs)
    }

    // MARK: Testi

    private func lastWeekCount(_ cards: [StoredCard]) -> Int {
        let start = Calendar.current.date(byAdding: .day, value: -7, to: .now) ?? .now
        return cards.prefix { $0.capturedAt >= start }.count
    }

    private static func dayText(_ date: Date) -> String {
        date.formatted(.dateTime.day().month(.abbreviated).locale(.app))
    }

    private static func placeAndDate(_ card: StoredCard) -> String {
        [card.spottedArea, dayText(card.capturedAt)].filter { !$0.isEmpty }.joined(separator: " · ")
    }
}

// MARK: - Quartieri

/// Gli spot di un quartiere (dall'area salvata nella carta), per l'elenco.
private struct AreaSummary: Identifiable {
    let name: String
    let isUnknown: Bool
    var ids: [UUID]
    var rarest: Rarity
    var latest: Date

    var id: String { name }

    /// Raggruppa per area; prima i quartieri con più spot, a parità il più recente.
    static func group(_ cards: [StoredCard]) -> [AreaSummary] {
        let unknown = String(localized: "Zona sconosciuta")
        var byName: [String: AreaSummary] = [:]
        for card in cards {
            let name = card.spottedArea.isEmpty ? unknown : card.spottedArea
            if var area = byName[name] {
                area.ids.append(card.id)
                if card.rarity.rank > area.rarest.rank { area.rarest = card.rarity }
                area.latest = max(area.latest, card.capturedAt)
                byName[name] = area
            } else {
                byName[name] = AreaSummary(name: name, isUnknown: name == unknown, ids: [card.id],
                                           rarest: card.rarity, latest: card.capturedAt)
            }
        }
        return byName.values.sorted {
            ($0.ids.count, $0.latest) > ($1.ids.count, $1.latest)
        }
    }
}

// MARK: - Righe

private extension View {
    func rowFrame() -> some View {
        padding(.horizontal, CSSpace.md)
            .padding(.vertical, CSSpace.sm)
            .frame(maxWidth: .infinity, minHeight: CSSize.minTap, alignment: .leading)
            .contentShape(Rectangle())
    }
}

/// Pressione di una riga: il fondo si accende (come le righe del pannello dello spot).
private struct MapRowStyle: ButtonStyle {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func makeBody(configuration: Configuration) -> some View {
        let pressed = configuration.isPressed
        configuration.label
            .background(pressed ? CSColor.nested : .clear)
            .opacity(pressed && reduceMotion ? 0.7 : 1)
            .animation(.spring(duration: 0.2, bounce: 0), value: pressed)
    }
}
