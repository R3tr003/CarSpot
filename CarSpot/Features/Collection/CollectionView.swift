import SwiftUI
import SwiftData

/// Garage: le auto che hai trovato, una carta per modello. In testa il segmento
/// Garage | Album (l'album di tutto il catalogo, `CatalogAlbumView`); poi valore a listino,
/// auto e avvistamenti, chip (Tutte, Preferite, rarità), colonne e ordine, griglia.
/// Il nome del tipo resta `CollectionView`: lo usa `RootShellView`.
struct CollectionView: View {
    /// Apre la fotocamera (stati vuoti).
    var onCapture: () -> Void = {}

    @Environment(SyncService.self) private var sync: SyncService?
    // Le ripetizioni (stessa auto già catturata) restano in cronologia, non nel Garage.
    @Query(filter: #Predicate<StoredCard> { $0.isRepeat == false },
           sort: \StoredCard.capturedAt, order: .reverse) private var stored: [StoredCard]
    @State private var model = GarageModel()
    @State private var cardsByID: [UUID: StoredCard] = [:]
    @State private var page = GaragePage.garage
    /// L'album (1000+ modelli) si costruisce una volta e poi resta vivo dietro al Garage:
    /// cambiare pagina non lo ricrea e il selettore non scatta.
    @State private var albumBuilt = false
    @AppStorage("garageColumns") private var columnCount = 2

    /// Cambia quando cambiano le carte che contano per il Garage.
    private var cardsSignature: Int {
        var hasher = Hasher()
        for card in stored {
            hasher.combine(card.id)
            hasher.combine(card.make)
            hasher.combine(card.model)
            hasher.combine(card.year)
            hasher.combine(card.rarityRaw)
            hasher.combine(card.isFavorite)
        }
        return hasher.finalize()
    }

    /// Primo ripristino dal cloud con il Garage ancora vuoto: le carte stanno arrivando.
    private var isRestoringFirst: Bool { sync?.isRestoring == true && stored.isEmpty }

    private var columns: Int { min(3, max(1, columnCount)) }

    private var density: SpotCardView.Density {
        switch columns {
        case 1: .full
        case 2: .medium
        default: .small
        }
    }

    var body: some View {
        NavigationStack {
            // Una scroll view per pagina: l'album ha la sua (testata agganciata, indice A–Z).
            ZStack {
                garage.pageVisible(page == .garage)
                if albumBuilt {
                    CatalogAlbumView(onCapture: onCapture) { topBar }
                        .pageVisible(page == .album)
                }
            }
            .toolbar(.hidden, for: .navigationBar)
            // Sfondo trasparente: sopra la card si deve vedere la mappa.
            .containerBackground(.clear, for: .navigation)
        }
        .task { await CatalogStore.shared.load() }
        // L'album si prepara poco dopo l'apertura, non al primo tocco su "Album".
        .task {
            try? await Task.sleep(for: .milliseconds(800))
            albumBuilt = true
        }
        .onChange(of: page) { if page == .album { albumBuilt = true } }
        .sensoryFeedback(.selection, trigger: page)
        // Correzioni di modello approvate nel frattempo: il pull porta solo le carte nuove.
        .task { _ = await CardCorrection.syncApproved(service: AppConfig.makeReviewService(), cards: stored) }
        .onChange(of: cardsSignature, initial: true) {
            cardsByID = Dictionary(stored.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
            model.update(cards: stored.map {
                GarageCard(id: $0.id, make: $0.make, model: $0.model, year: $0.year,
                           rarity: $0.rarity, capturedAt: $0.capturedAt, isFavorite: $0.isFavorite)
            })
        }
    }

    private var garage: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: CSSpace.lg) {
                topBar
                content
            }
            .padding(.horizontal, CSSpace.lg)
            .padding(.top, CSSpace.lg)
            .padding(.bottom, CSSize.tabBarClearance)
        }
        .scrollIndicators(.hidden)
        .scrollContentBackground(.hidden)
    }

    /// Titolo e segmento Garage | Album: uguali nelle due pagine, così il segmento non salta.
    private var topBar: some View {
        VStack(alignment: .leading, spacing: CSSpace.md) {
            SheetHeader(title: "Garage")
            CSSegmentedControl("Mostra", selection: $page, options: [.garage, .album]) {
                $0 == .garage ? Text("Garage") : Text("Album")
            }
        }
    }

    // MARK: - Contenuto

    @ViewBuilder private var content: some View {
        if !model.isReady || isRestoringFirst {
            KPIStripSkeleton()
            gridSkeleton
        } else if model.entries.isEmpty {
            emptyGarage
        } else {
            kpis
            // Controlli vicini fra loro, più aria prima della griglia.
            VStack(alignment: .leading, spacing: CSSpace.xs) {
                GarageChips(counts: model.counts, total: model.entries.count,
                            favorites: model.entries.count(where: \.isFavorite),
                            rarity: model.rarity, favoritesOnly: model.favoritesOnly,
                            onRarity: { model.setRarity($0) },
                            onFavorites: { model.setFavoritesOnly($0) },
                            onAll: { model.setFavoritesOnly(false); model.setRarity(nil) })
                layoutBar
            }
            if model.visible.isEmpty {
                noResults
            } else {
                grid
            }
        }
    }

    private var kpis: some View {
        let value = model.listValue
        let count = model.entries.count
        return VStack(alignment: .leading, spacing: CSSpace.xs) {
            KPIStrip([
                .init("Valore a listino",
                      value: value.priced > 0 ? ModelFacts.compactEuros(value.total) : "—",
                      spokenValue: value.priced > 0 ? nil : String(localized: "Non disponibile")),
                .init("Auto", value: "\(count)"),
                .init("Avvistamenti", value: "\(stored.count)")
            ])
            // Il valore è la somma dei prezzi da nuova: si dice su quante auto è calcolato.
            if value.priced < count {
                Text(value.priced == 0
                     ? String(localized: "Prezzi di listino non ancora disponibili")
                     : String(localized: "Listino da nuova noto per \(value.priced) auto su \(count)"))
                    .font(CSFont.caption(12))
                    .foregroundStyle(CSColor.inkSecondary)
            }
        }
    }

    // MARK: - Griglia, colonne e ordine

    private var layoutBar: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: CSSpace.sm) {
                columnPicker
                Spacer(minLength: 0)
                sortMenu
            }
            VStack(alignment: .leading, spacing: CSSpace.sm) {
                columnPicker
                sortMenu
            }
        }
    }

    private var columnPicker: some View {
        CSSegmentedControl("Colonne", selection: Binding(get: { columns }, set: { columnCount = $0 }),
                           options: [1, 2, 3]) { count in
            switch count {
            case 1: Text(Image(systemName: "rectangle.portrait")).accessibilityLabel("Una colonna")
            case 2: Text(Image(systemName: "square.grid.2x2")).accessibilityLabel("Due colonne")
            default: Text(Image(systemName: "square.grid.3x3")).accessibilityLabel("Tre colonne")
            }
        }
        .fixedSize()
        .sensoryFeedback(.selection, trigger: columnCount)
    }

    private var sortMenu: some View {
        Menu {
            Picker("Ordina per", selection: Binding(get: { model.sort }, set: { model.setSort($0) })) {
                ForEach(GarageSort.allCases) { Text($0.title).tag($0) }
            }
        } label: {
            HStack(spacing: CSSpace.xxs) {
                Image(systemName: "arrow.up.arrow.down").font(CSFont.micro)
                Text(model.sort.title)
            }
            .font(CSFont.caption(13))
            .foregroundStyle(CSColor.inkSecondary)
            .lineLimit(1)
            .padding(.horizontal, CSSpace.md)
            .frame(minHeight: CSSize.minTap)
            .background(Capsule().fill(CSColor.nested))
            .contentShape(Capsule())
        }
        .accessibilityLabel("Ordina per")
        .accessibilityValue(Text(model.sort.title))
    }

    /// Una sola griglia lazy; i filtri cambiano di colpo (niente animazioni sulle liste lunghe).
    private var grid: some View {
        let gap = columns == 1 ? CSSpace.lg : CSSpace.sm
        return LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: gap), count: columns),
                         spacing: gap) {
            ForEach(model.visible) { entry in
                if let card = cardsByID[entry.id] {
                    GarageCell(card: card, entry: entry, density: density) { toggleFavorite(entry) }
                }
            }
        }
    }

    /// Le preferite valgono per il modello: tutte le sue copie.
    private func toggleFavorite(_ entry: GarageEntry) {
        let value = !entry.isFavorite
        for id in entry.cardIDs { if let card = cardsByID[id] { card.isFavorite = value } }
    }

    private var gridSkeleton: some View {
        HStack(spacing: columns == 1 ? CSSpace.lg : CSSpace.sm) {
            ForEach(0..<columns, id: \.self) { _ in
                SkeletonBlock(cornerRadius: density == .full ? CSRadius.card : CSRadius.md)
                    .aspectRatio(0.7, contentMode: .fit)
            }
        }
        // Le carte del Garage sono chiare anche in scuro: lo scheletro ha lo stesso tono.
        .environment(\.colorScheme, .light)
        .skeletonLoading()
    }

    // MARK: - Stati vuoti

    private var emptyGarage: some View {
        Surface(.group) {
            VStack(alignment: .leading, spacing: CSSpace.md) {
                Text("Il tuo garage è vuoto: cattura la prima auto che ti colpisce")
                    .font(CSFont.body(15)).foregroundStyle(CSColor.ink)
                    .fixedSize(horizontal: false, vertical: true)
                PrimaryButton(title: "Cattura", icon: "camera.viewfinder", action: onCapture)
            }
        }
    }

    @ViewBuilder private var noResults: some View {
        Surface(.group) {
            VStack(spacing: CSSpace.md) {
                if let rarity = model.rarity {
                    Text("Nessuna auto \(rarity.localizedName)")
                        .font(CSFont.title(20)).foregroundStyle(CSColor.ink)
                    GhostButton(title: "Togli il filtro \(rarity.localizedName)") { model.setRarity(nil) }
                } else {
                    Text("Nessuna preferita")
                        .font(CSFont.title(20)).foregroundStyle(CSColor.ink)
                    Text("Tieni premuta una carta e scegli Aggiungi alle preferite.")
                        .font(CSFont.body(15)).foregroundStyle(CSColor.inkSecondary)
                    GhostButton(title: "Mostra tutte") { model.setFavoritesOnly(false) }
                }
            }
            .multilineTextAlignment(.center)
            .frame(maxWidth: .infinity)
        }
    }
}

// MARK: - Pagine e chip

/// Pagina del pannello Garage.
enum GaragePage: Hashable { case garage, album }

private extension View {
    /// Pagina del Garage nascosta: resta costruita ma non si vede, non si tocca e VoiceOver la salta.
    func pageVisible(_ visible: Bool) -> some View {
        opacity(visible ? 1 : 0)
            .allowsHitTesting(visible)
            .accessibilityHidden(!visible)
    }
}

/// "Tutte 12 · ♥ Preferite 3 · ● Comune 5 · ● Rara 4 …": "Tutte" una volta sola, Preferite
/// e rarità si combinano. Selezionato = pieno (accent, o il colore della rarità) con testo inverso.
private struct GarageChips: View {
    let counts: [Rarity: Int]
    let total: Int
    let favorites: Int
    let rarity: Rarity?
    let favoritesOnly: Bool
    let onRarity: (Rarity?) -> Void
    let onFavorites: (Bool) -> Void
    let onAll: () -> Void

    var body: some View {
        ScrollView(.horizontal) {
            HStack(spacing: CSSpace.sm) {
                chip(title: String(localized: "Tutte"), count: total, icon: nil, dot: nil,
                     fill: CSColor.accent, onFill: CSColor.inkInverse,
                     selected: rarity == nil && !favoritesOnly, action: onAll)
                chip(title: String(localized: "Preferite"), count: favorites, icon: "heart.fill", dot: nil,
                     fill: CSColor.accent, onFill: CSColor.inkInverse,
                     selected: favoritesOnly) { onFavorites(!favoritesOnly) }
                ForEach(Rarity.allCases) { item in
                    chip(title: item.localizedName, count: counts[item] ?? 0, icon: nil, dot: item.color,
                         fill: item.color, onFill: CSColor.inkOnBright,
                         selected: rarity == item) { onRarity(rarity == item ? nil : item) }
                }
            }
        }
        .scrollIndicators(.hidden)
        .scrollClipDisabled()
        .sensoryFeedback(.selection, trigger: rarity)
        .sensoryFeedback(.selection, trigger: favoritesOnly)
    }

    /// `onFill`: testo sopra il riempimento scelto (sempre scuro sui colori di rarità).
    private func chip(title: String, count: Int, icon: String?, dot: Color?, fill: Color, onFill: Color,
                      selected: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: CSSpace.xs) {
                if let dot {
                    Circle().fill(dot).frame(width: CSSize.statusDot, height: CSSize.statusDot)
                        .opacity(selected ? 0 : 1)
                }
                if let icon { Image(systemName: icon).font(CSFont.micro) }
                Text(title)
                Text("\(count)").monospacedDigit()
                    .foregroundStyle(selected ? onFill : CSColor.inkTertiary)
            }
            .font(CSFont.caption(13))
            .foregroundStyle(selected ? onFill : CSColor.inkSecondary)
            .lineLimit(1)
            .fixedSize()
            .padding(.horizontal, CSSpace.md)
            .frame(minHeight: CSSize.minTap)
            .background(Capsule().fill(selected ? fill : CSColor.nested))
            .contentShape(Capsule())
        }
        .buttonStyle(CSPressStyle())
        .accessibilityLabel(title)
        .accessibilityValue(String(localized: "\(count) auto"))
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}

// MARK: - Cella

private struct GarageCell: View {
    let card: StoredCard
    let entry: GarageEntry
    let density: SpotCardView.Density
    let onToggleFavorite: () -> Void

    @Environment(SyncService.self) private var sync: SyncService?
    /// Vibra solo per i tocchi fatti qui: il cuore del dettaglio ha già il suo feedback.
    @State private var favoriteTaps = 0

    private var favoriteTitle: LocalizedStringKey {
        entry.isFavorite ? "Togli dalle preferite" : "Aggiungi alle preferite"
    }

    var body: some View {
        let spot = card.asSpotCard(failedPhotos: sync?.failedPhotos ?? [])
        NavigationLink {
            CardDetailView(card: spot)
        } label: {
            SpotCardView(card: spot, catalog: entry.catalog,
                         density: density, compact: true,
                         copies: entry.sightings, isFavorite: entry.isFavorite)
        }
        .buttonStyle(CSPressStyle())
        .contentShape(.contextMenuPreview,
                      RoundedRectangle(cornerRadius: density == .full ? CSRadius.card : CSRadius.md, style: .continuous))
        .contextMenu {
            Button(action: toggleFavorite) {
                Label(favoriteTitle, systemImage: entry.isFavorite ? "heart.slash" : "heart")
            }
        }
        .accessibilityAction(named: Text(favoriteTitle), toggleFavorite)
        .sensoryFeedback(.selection, trigger: favoriteTaps)
    }

    private func toggleFavorite() {
        favoriteTaps += 1
        onToggleFavorite()
    }
}

#Preview {
    CollectionView()
        .modelContainer(for: StoredCard.self, inMemory: true)
        .preferredColorScheme(.dark)
}
