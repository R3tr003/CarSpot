import SwiftUI
import SwiftData

/// Dettaglio di un modello dell'album: carta standard, versioni (trovate e da trovare),
/// le tue foto, dati e attribuzione dell'immagine. `CardDetailView` resta per la singola foto.
struct ModelDetailView: View {
    let modelId: String

    /// Tutto ciò che dipende dall'abbinamento delle carte, calcolato fuori dal `body`.
    private struct Detail {
        let rows: [AlbumVariantRow]
        let entry: AlbumModelEntry
        let photos: [StoredCard]
    }

    @Query(filter: #Predicate<StoredCard> { $0.isRepeat == false },
           sort: \StoredCard.capturedAt, order: .reverse) private var stored: [StoredCard]
    @State private var detail: Detail?
    /// Voce della griglia di provenienza: la carta c'è già al primo frame.
    @State private var entry: AlbumModelEntry?
    /// `model_detail_opened` una volta sola per apertura (il calcolo si ripete se cambiano le carte).
    @State private var tracked = false

    init(modelId: String, initialEntry: AlbumModelEntry? = nil) {
        self.modelId = modelId
        _entry = State(initialValue: initialEntry)
    }

    private var store: CatalogStore { CatalogStore.shared }

    /// Cambia quando cambiano le carte o il catalogo: rifà l'abbinamento fuori dal main actor.
    private var matchKey: Int {
        var hasher = Hasher()
        for card in stored {
            hasher.combine(card.id)
            hasher.combine(card.make)
            hasher.combine(card.model)
        }
        hasher.combine(store.index?.modelCount)
        return hasher.finalize()
    }

    var body: some View {
        ZStack {
            CSColor.panel.ignoresSafeArea()
            if let index = store.index, let model = index.model(id: modelId),
               let make = index.make(id: model.makeId) {
                content(index: index, model: model, make: make)
            } else if store.index == nil {
                // Catalogo ancora in caricamento: la forma della pagina, non "non trovato".
                VStack(spacing: CSSpace.xl) {
                    heroSkeleton
                    versionsSkeleton
                }
                .padding(CSSpace.lg)
                .frame(maxHeight: .infinity, alignment: .top)
            } else {
                Text("Modello non trovato")
                    .font(CSFont.body(16)).foregroundStyle(CSColor.inkSecondary)
            }
        }
        .navigationTitle(title)
        .toolbarTitleDisplayMode(.inline)
        .task(id: matchKey) { await refresh() }
    }

    private var title: String {
        guard let index = store.index, let model = index.model(id: modelId),
              let make = index.make(id: model.makeId) else { return "" }
        return "\(make.name) \(index.displayName(of: model))"
    }

    // MARK: - Calcolo

    private func refresh() async {
        guard let index = store.index, let matcher = store.matcher,
              let model = index.model(id: modelId), let make = index.make(id: model.makeId) else { return }
        let cards = stored.map {
            OwnedCard(id: $0.id, make: $0.make, model: $0.model, year: $0.year,
                      rarity: $0.rarity, capturedAt: $0.capturedAt)
        }
        let matches = await makeAlbumMatches(cards: cards, matcher: matcher)
        guard !Task.isCancelled else { return }

        let rows = AlbumBuilder.variantRows(modelId: modelId, index: index, matches: matches)
        let byID = Dictionary(stored.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        let photos = matches.cards(forModel: modelId).compactMap { byID[$0.id] }
        let entry = makeEntry(index: index, model: model, make: make, rows: rows)
        self.entry = entry
        detail = Detail(rows: rows, entry: entry, photos: photos)
        if !tracked {
            tracked = true
            AppServices.analytics.track(.modelDetailOpened(
                make: make.name, isFound: entry.isFound, versionsCount: rows.filter { !$0.isOtherVersion }.count))
        }
    }

    /// Voce della carta grande, ricavata dalle righe delle versioni.
    private func makeEntry(index: CatalogIndex, model: CatalogModel, make: CatalogMake,
                           rows: [AlbumVariantRow]) -> AlbumModelEntry {
        let variants = rows.filter { !$0.isOtherVersion }
        let found = rows.filter(\.isFound)
        let order = Rarity.allCases
        let best = found.max { (order.firstIndex(of: $0.rarity) ?? 0) < (order.firstIndex(of: $1.rarity) ?? 0) }
        let base = index.baseVariant(ofModel: modelId)
        let rarity = best?.rarity ?? base.map(index.catalogRarity(of:)) ?? .comune
        let image = variants.first { $0.isFound && $0.image != nil }?.image ?? base?.image
        return AlbumModelEntry(
            id: modelId, makeName: make.name, name: index.displayName(of: model),
            bodyType: model.bodyType, rarity: rarity, isFound: !found.isEmpty,
            copies: found.reduce(0) { $0 + $1.copies }, isNew: false,
            versionsFound: variants.filter(\.isFound).count,
            versionsTotal: index.variants(ofModel: modelId).count, image: image
        )
    }

    // MARK: - Skeleton

    /// Carta grande, titolo e badge in arrivo (apertura senza la voce della griglia).
    private var heroSkeleton: some View {
        VStack(spacing: CSSpace.xl) {
            SkeletonBlock(cornerRadius: CSRadius.card)
                .aspectRatio(ModelHeroCard.Metrics.aspect, contentMode: .fit)
                .frame(maxWidth: ModelHeroCard.Metrics.maxWidth)
                .padding(.top, CSSpace.sm)
            VStack(spacing: CSSpace.sm) {
                SkeletonLine(width: 180, height: 20)
                SkeletonLine(width: 80, height: 22)
            }
        }
        .frame(maxWidth: .infinity)
        .skeletonLoading()
    }

    /// Gruppo "Versioni" mentre l'abbinamento delle carte gira fuori dal main actor.
    private var versionsSkeleton: some View {
        Surface(.group) {
            VStack(alignment: .leading, spacing: CSSpace.md) {
                SkeletonLine(width: 70)
                ForEach(0..<2, id: \.self) { _ in
                    HStack(spacing: CSSpace.md) {
                        SkeletonBlock()
                            .frame(width: VersionRow.Metrics.thumbnail, height: VersionRow.Metrics.thumbnail)
                        VStack(alignment: .leading, spacing: CSSpace.xs) {
                            SkeletonLine(width: 140)
                            SkeletonLine(width: 90)
                        }
                    }
                }
            }
        }
        .skeletonLoading()
    }

    // MARK: - Contenuto

    private func content(index: CatalogIndex, model: CatalogModel, make: CatalogMake) -> some View {
        let facts = index.detailsOrSample(ofModel: modelId).map(ModelFacts.init)
        return ScrollView {
            VStack(spacing: CSSpace.xl) {
                if let entry {
                    ModelHeroCard(entry: entry)

                    VStack(spacing: CSSpace.sm) {
                        Text("\(make.name) \(entry.name)")
                            .font(CSFont.title(22)).foregroundStyle(CSColor.ink)
                            .multilineTextAlignment(.center)
                        RarityBadge(rarity: entry.rarity)
                        if !entry.isFound {
                            Text("Non l'hai ancora trovata. Fotografala per sbloccare la carta.")
                                .font(CSFont.body(15)).foregroundStyle(CSColor.inkSecondary)
                                .multilineTextAlignment(.center)
                                .padding(.top, CSSpace.xs)
                        }
                    }
                    .frame(maxWidth: .infinity)
                } else {
                    heroSkeleton
                }

                // Il "retro della carta": numeri e due righe sul modello, prima delle versioni.
                if let facts {
                    let headline = facts.headline
                    if !headline.isEmpty { KPIStrip(headline) }
                    if let text = facts.description { FactsTextGroup(title: "In breve", text: text) }
                }

                if let detail {
                    if !detail.rows.isEmpty {
                        versionsGroup(detail, bodyType: model.bodyType)
                    }
                    if !detail.photos.isEmpty { photosGroup(detail.photos) }
                } else {
                    versionsSkeleton
                }

                if let facts {
                    detailsSections(facts, model: model, make: make)
                } else {
                    FactsGroup(lines: baseLines(model: model, make: make))
                }
                attribution(entry?.image)
            }
            .padding(CSSpace.lg)
            .padding(.bottom, CSSpace.xxl)
        }
        .scrollIndicators(.hidden)
    }

    // MARK: - Versioni

    private func versionsGroup(_ detail: Detail, bodyType: BodyType) -> some View {
        Surface(.group, padding: nil) {
            VStack(alignment: .leading, spacing: 0) {
                Text("Versioni").eyebrow()
                    .accessibilityAddTraits(.isHeader)
                    .padding(.horizontal, CSSpace.md).padding(.top, CSSpace.md).padding(.bottom, CSSpace.xs)
                LazyVStack(alignment: .leading, spacing: 0) {
                    ForEach(detail.rows) { row in
                        if row.id != detail.rows.first?.id { SurfaceDivider(inset: CSSpace.md) }
                        VersionRow(row: row, bodyType: bodyType)
                    }
                }
            }
        }
    }

    // MARK: - I tuoi avvistamenti

    /// Giorno e zona di ogni avvistamento: le foto stanno nel dettaglio della carta ("Il tuo scatto").
    private func photosGroup(_ photos: [StoredCard]) -> some View {
        Surface(.group) {
            VStack(alignment: .leading, spacing: CSSpace.xs) {
                Text("I tuoi avvistamenti").eyebrow().accessibilityAddTraits(.isHeader)
                ForEach(photos.indices, id: \.self) { i in
                    if i > 0 { SurfaceDivider() }
                    SightingRow(card: photos[i])
                }
            }
        }
    }

    // MARK: - Dati e attribuzione

    /// Scheda completa: dati tecnici (con nota se stimati), generazioni, curiosità, origine.
    @ViewBuilder
    private func detailsSections(_ facts: ModelFacts, model: CatalogModel, make: CatalogMake) -> some View {
        VStack(spacing: CSSpace.xs) {
            FactsGroup(title: "Dati tecnici", lines: facts.technical(bodyType: model.bodyType))
            if facts.isEstimated { EstimatedDataNote() }
        }
        GenerationsGroup(lines: facts.generations,
                         owned: facts.generationIDs(containing: detail?.photos.compactMap {
                             CaptureYear.estimate($0.year, capturedAt: $0.capturedAt)
                         } ?? []))
        if let text = facts.funFact { FactsTextGroup(title: "Curiosità", text: text) }
        // Anni e paese della marca restano qui; la carrozzeria è già nei dati tecnici.
        FactsGroup(title: "Origine", lines: Array(baseLines(model: model, make: make).dropFirst()) + facts.origin)
    }

    /// Righe che esistono per ogni modello, anche senza scheda: carrozzeria, anni, paese.
    private func baseLines(model: CatalogModel, make: CatalogMake) -> [ModelFacts.Line] {
        let body = model.bodyType.localizedName
        var lines: [ModelFacts.Line] = [.init(label: "Carrozzeria", value: .init(text: body, spoken: body))]
        if let years = yearsText(model) { lines.append(.init(label: "Anni", value: years)) }
        if let code = make.country, let name = Locale.app.localizedString(forRegionCode: code) {
            lines.append(.init(label: "Paese", value: .init(text: name, spoken: name)))
        }
        return lines
    }

    /// "2016–2020", "dal 2012" (ancora in produzione) o nulla.
    private func yearsText(_ model: CatalogModel) -> ModelFacts.Value? {
        guard model.yearStart != nil else { return nil }
        return ModelFacts.years(start: model.yearStart, end: model.yearEnd)
    }

    @ViewBuilder private func attribution(_ image: CatalogImage?) -> some View {
        if let image {
            let text = attributionText(image)
            Group {
                if let url = image.sourceURL {
                    Link(destination: url) {
                        Text(text).underline()
                            .frame(maxWidth: .infinity, minHeight: CSSize.minTap)
                            .contentShape(.rect)
                    }
                } else {
                    Text(text)
                }
            }
            .font(CSFont.caption(12))
            .foregroundStyle(CSColor.inkSecondary)
            .multilineTextAlignment(.center)
            .frame(maxWidth: .infinity)
        }
    }

    private func attributionText(_ image: CatalogImage) -> String {
        var text = String(localized: "Immagine: \(image.author) · \(image.license) · Wikimedia Commons")
        if image.modified { text += " · " + String(localized: "modificata") }
        return text
    }
}

// MARK: - Carta grande

/// Carta grande con inclinazione. Possiede il `MotionManager`: è l'unica view che legge
/// roll e pitch, così il giroscopio (60 Hz) non rivaluta il resto del dettaglio.
private struct ModelHeroCard: View {
    let entry: AlbumModelEntry

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var motion = MotionManager()

    fileprivate enum Metrics {
        static let aspect = 0.7
        static let maxWidth: CGFloat = 280
        static let tilt: Double = 8
        static let perspective: CGFloat = 0.6
    }

    var body: some View {
        // Con Reduce Motion la carta resta ferma.
        let roll = reduceMotion ? 0 : motion.roll
        let pitch = reduceMotion ? 0 : motion.pitch
        ModelCardView(entry: entry, style: .hero, roll: roll, pitch: pitch)
            .rotation3DEffect(.degrees(roll * Metrics.tilt), axis: (x: 0, y: 1, z: 0),
                              perspective: Metrics.perspective)
            .rotation3DEffect(.degrees(-pitch * Metrics.tilt), axis: (x: 1, y: 0, z: 0),
                              perspective: Metrics.perspective)
            .frame(maxWidth: Metrics.maxWidth)
            .padding(.top, CSSpace.sm)
            .onAppear { if !reduceMotion { motion.start() } }
            .onDisappear { motion.stop() }
    }
}

// MARK: - Riga versione

private struct VersionRow: View {
    let row: AlbumVariantRow
    let bodyType: BodyType

    fileprivate enum Metrics {
        static let thumbnail: CGFloat = 52
        static let dot: CGFloat = 7
    }

    var body: some View {
        // Ad accessibilità grande la riga va in colonna.
        ViewThatFits(in: .horizontal) {
            HStack(spacing: CSSpace.sm) {
                thumbnail
                texts
                Spacer(minLength: CSSpace.xs)
                copiesPill
            }
            VStack(alignment: .leading, spacing: CSSpace.xs) {
                thumbnail
                texts
                copiesPill
            }
        }
        .padding(.horizontal, CSSpace.md)
        .padding(.vertical, CSSpace.sm)
        .frame(maxWidth: .infinity, minHeight: CSSize.minTap, alignment: .leading)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(spoken)
    }

    @ViewBuilder private var thumbnail: some View {
        // Immagine del catalogo anche per le versioni trovate: la foto sta in "Il tuo scatto".
        CatalogImageView(image: row.image, bodyType: bodyType, silhouette: !row.isFound,
                         maxPixel: 160,
                         tint: row.isFound ? row.rarity.color.opacity(0.5) : albumSilhouette)
            .frame(width: Metrics.thumbnail, height: Metrics.thumbnail)
    }

    private var texts: some View {
        VStack(alignment: .leading, spacing: CSSpace.xxs) {
            Text(row.name)
                .font(CSFont.body(16))
                .foregroundStyle(row.isFound ? CSColor.ink : CSColor.inkSecondary)
                .lineLimit(3)
            HStack(spacing: CSSpace.xs) {
                Circle().fill(row.rarity.color).frame(width: Metrics.dot, height: Metrics.dot)
                Text(row.rarity.displayName)
                if row.isOtherVersion { Text("· Altra versione") }
            }
            .font(CSFont.caption(12)).foregroundStyle(CSColor.inkSecondary)
        }
    }

    @ViewBuilder private var copiesPill: some View {
        if row.copies > 1 { CountPill("×\(row.copies)") }
    }

    private var spoken: String {
        var parts = [row.name, row.rarity.localizedName]
        if row.isOtherVersion { parts.append(String(localized: "altra versione")) }
        parts.append(row.isFound ? String(localized: "trovata") : String(localized: "da trovare"))
        if row.copies > 1 { parts.append(String(localized: "\(row.copies) copie")) }
        return parts.joined(separator: ", ")
    }
}

// MARK: - Foto dell'utente

/// Riga di un avvistamento: giorno, zona e rarità; tocco -> dettaglio della carta.
private struct SightingRow: View {
    let card: StoredCard
    @Environment(SyncService.self) private var sync: SyncService?

    var body: some View {
        NavigationLink {
            CardDetailView(card: card.asSpotCard(failedPhotos: sync?.failedPhotos ?? []), source: "model_detail")
        } label: {
            HStack(spacing: CSSpace.sm) {
                Circle().fill(card.rarity.color)
                    .frame(width: CSSize.statusDot, height: CSSize.statusDot)
                VStack(alignment: .leading, spacing: 2) {
                    Text(card.capturedAt.formatted(.dateTime.day().month(.abbreviated).year().locale(.app)))
                        .font(CSFont.body(15)).foregroundStyle(CSColor.ink)
                    if !card.spottedArea.isEmpty {
                        Text(card.spottedArea)
                            .font(CSFont.caption(13)).foregroundStyle(CSColor.inkSecondary)
                            .lineLimit(1)
                    }
                }
                Spacer(minLength: CSSpace.sm)
                Image(systemName: "chevron.right")
                    .font(CSFont.caption(13)).foregroundStyle(CSColor.inkSecondary)
                    .accessibilityHidden(true)
            }
            .frame(maxWidth: .infinity, minHeight: CSSize.minTap, alignment: .leading)
            .contentShape(.rect)
        }
        .buttonStyle(CSPressStyle())
        .accessibilityElement(children: .combine)
        .accessibilityValue(card.rarity.localizedName)
    }
}

