import SwiftUI

/// La carta collezionabile. La rarità si legge dalla "carta" (velo del suo colore, oro per
/// la Leggendaria), dal materiale (opaca, bordo metallico, bordo foil, foil intero) e dal
/// badge, mai da un alone. Riflesso e foil seguono l'inclinazione.
/// L'immagine è quella scontornata del catalogo, mai la foto dell'utente (che sta in Cattura,
/// in "Il tuo scatto" del dettaglio e sulla mappa). Senza catalogo: sagoma neutra col nome.
/// I dati della scheda sono tutti facoltativi: la carta salta ciò che manca.
/// `compact` = in griglia: niente foil, riflessi né inclinazione.
struct SpotCardView: View {
    /// Quanta informazione ci sta: `full` carta grande (dettaglio, reveal, griglia a 1 colonna),
    /// `medium` griglia a 2 colonne (2 numeri), `small` griglia a 3 (nome, immagine, rarità).
    enum Density { case full, medium, small }

    let card: SpotCard
    /// Modello del catalogo abbinato alla carta (nome, periodo, immagine, scheda).
    var catalog: CardCatalogInfo? = nil
    var roll: Double = 0
    var pitch: Double = 0
    var density: Density = .full
    var compact: Bool = false
    /// Avvistamenti di questo modello in collezione: mostrati quando > 1.
    var copies: Int = 1
    /// Preferita nel Garage: cuore nel piede.
    var isFavorite: Bool = false

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    /// Tema fuori dalla carta (dentro è sempre chiaro): decide solo l'ombra.
    @Environment(\.colorScheme) private var colorScheme

    private var shape: RoundedRectangle {
        RoundedRectangle(cornerRadius: density == .full ? CSRadius.card : CSRadius.md, style: .continuous)
    }
    private var color: Color { card.rarity.color }
    private var facts: ModelFacts? { catalog?.details.map(ModelFacts.init) }
    /// Nome della versione del catalogo se riconosciuta ("DBS"), altrimenti quello della carta.
    private var modelName: String { catalog?.name ?? card.model }
    /// Inclinazione effettiva: ferma con Riduci movimento e nella versione compatta.
    private var tiltRoll: Double { reduceMotion || compact ? 0 : roll }
    private var tiltPitch: Double { reduceMotion || compact ? 0 : pitch }

    var body: some View {
        let facts = facts
        VStack(alignment: .leading, spacing: density == .full ? CSSpace.sm : CSSpace.xs) {
            header

            // Parallasse: disattivato con Reduce Motion.
            art.offset(x: tiltRoll * 8, y: tiltPitch * 6)

            if density == .full, let text = facts?.description {
                Text(text)
                    .font(CSFont.caption(12))
                    .foregroundStyle(CSColor.inkSecondary)
                    .lineLimit(2)
            }
            if density != .small { statsRow(stats(facts)) }
            if density == .full, let price = facts?.listPrice { priceRow(price) }
            footer
        }
        .padding(density == .full ? CSSpace.md : CSSpace.sm)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .background { paper }
        .aspectRatio(0.7, contentMode: .fit)
        // Layout a proporzione fissa: il Dynamic Type è limitato.
        .dynamicTypeSize(...DynamicTypeSize.xLarge)
        .overlay {
            RarityFrame(rarity: card.rarity, shape: shape,
                        roll: tiltRoll, pitch: tiltPitch, compact: compact)
        }
        // Carta pastello anche in scuro: dentro la carta i token si risolvono in chiaro.
        .environment(\.colorScheme, .light)
        .shadow(color: .black.opacity(Self.shadowOpacity(dark: colorScheme == .dark, compact: compact)),
                radius: compact ? 10 : 20, y: compact ? 6 : 14)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(accessibilityLabelText)
        .accessibilityValue(accessibilityValueText(facts))
    }

    // MARK: - Fondo

    /// Fondo pieno pastello della rarità, uguale nei due temi.
    private var paper: some View {
        shape.fill(card.rarity.cardSurface)
    }

    /// Ombra neutra: piena sul fondo scuro, leggera sul chiaro (niente ombre nere pesanti).
    static func shadowOpacity(dark: Bool, compact: Bool) -> Double {
        dark ? (compact ? 0.3 : 0.5) : (compact ? 0.08 : 0.14)
    }

    // MARK: - Immagine

    /// Immagine scontornata del catalogo; senza catalogo la sagoma neutra.
    private var art: some View {
        Color.clear
            .frame(maxWidth: .infinity, minHeight: 48, maxHeight: .infinity)
            .overlay {
                if let catalog {
                    CatalogImageView(image: catalog.image, bodyType: catalog.bodyType,
                                     maxPixel: density == .full ? 800 : 400, tint: albumSilhouette)
                } else {
                    Image(systemName: "car.side.fill")
                        .resizable()
                        .scaledToFit()
                        .padding(CSSpace.sm)
                        .foregroundStyle(albumSilhouette)
                        .accessibilityHidden(true)
                }
            }
    }

    // MARK: - Testata

    private var titleSize: CGFloat {
        switch density {
        case .full: 21
        case .medium: 16
        case .small: 14
        }
    }

    private var header: some View {
        HStack(alignment: .top, spacing: CSSpace.xs) {
            VStack(alignment: .leading, spacing: density == .small ? 0 : CSSpace.xxs) {
                // Marca in maiuscoletto, senza spaziatura.
                Text(card.make)
                    .font(CSFont.caption(12).weight(.semibold).smallCaps())
                    .foregroundStyle(CSColor.inkSecondary)
                    // Fattori di riduzione: mai sotto gli 11 pt (12 → 11).
                    .lineLimit(1).minimumScaleFactor(11 / 12)
                // In griglia due righe sempre riservate: le immagini di una riga restano alte uguali.
                Text(modelName)
                    .font(CSFont.title(titleSize))
                    .foregroundStyle(CSColor.ink)
                    .lineLimit(2, reservesSpace: density != .full)
                    .minimumScaleFactor(max(0.7, 11 / titleSize))
                if density != .small { metaLine }
            }
            Spacer(minLength: 0)
            if copies > 1 && density != .small { sightingsPill }
        }
    }

    /// Periodo del modello dal catalogo; fuori catalogo l'anno stimato, se non è quello della cattura.
    private var yearsText: String? {
        if let catalog { return catalog.years?.text }
        return card.estimatedYear.map { String($0) }
    }

    /// "2007–2012 [Sportiva]": periodo e pillola del segmento; se non ci stanno, solo il periodo.
    @ViewBuilder private var metaLine: some View {
        let years = yearsText
        let segment = facts?.segmentLabel
        if years != nil || segment != nil {
            ViewThatFits(in: .horizontal) {
                HStack(spacing: CSSpace.xs) {
                    if let years { yearsLabel(years) }
                    if let segment { segmentPill(segment) }
                }
                if let years { yearsLabel(years) } else if let segment { segmentPill(segment) }
            }
        }
    }

    private func yearsLabel(_ text: String) -> some View {
        Text(text)
            .font(CSFont.caption(12)).monospacedDigit()
            .foregroundStyle(CSColor.inkSecondary)
            .lineLimit(1)
            .fixedSize()
    }

    private func segmentPill(_ text: String) -> some View {
        Text(text)
            .font(CSFont.micro).fontWeight(.semibold)
            .foregroundStyle(CSColor.ink)
            .lineLimit(1)
            .fixedSize()
            .padding(.horizontal, CSSpace.xs)
            .padding(.vertical, 2)
            .background(Capsule().fill(CSColor.nested))
    }

    /// Occhio + numero: quante volte hai avvistato il modello.
    private var sightingsPill: some View {
        HStack(spacing: 3) {
            Image(systemName: "eye.fill")
            Text("\(copies)").monospacedDigit()
        }
        .font(CSFont.micro)
        .foregroundStyle(CSColor.ink)
        .padding(.horizontal, 7)
        .padding(.vertical, 3)
        .background(Capsule().fill(CSColor.nested))
        .accessibilityHidden(true)
    }

    // MARK: - Numeri

    /// Un numero della carta: valore grande, etichetta con l'unità sotto. `narrow` è il
    /// ripiego per le colonne strette ("da 65" invece di "65–280").
    private struct Stat {
        let value: ModelFacts.Value
        var narrow: ModelFacts.Value? = nil
        let label: LocalizedStringResource
    }

    /// Potenza (CV, intervallo fra le versioni), 0–100 e, nella carta grande, velocità.
    /// La scheda dà 0–100 e velocità della versione più veloce: con più motori lo dice "top".
    private func stats(_ facts: ModelFacts?) -> [Stat] {
        guard let facts else { return [] }
        let top = facts.hasPowerRange
        var items: [Stat] = []
        if let hp = facts.cardHorsepower { items.append(Stat(value: hp.range, narrow: hp.from, label: "CV")) }
        if let v = facts.acceleration { items.append(Stat(value: v, label: top ? "0–100 top" : "0–100")) }
        if density == .full, let v = facts.topSpeedNumber {
            items.append(Stat(value: v, label: top ? "km/h top" : "km/h"))
        }
        return items
    }

    @ViewBuilder private func statsRow(_ items: [Stat]) -> some View {
        if !items.isEmpty {
            let size: CGFloat = density == .full ? 17 : 15
            HStack(alignment: .top, spacing: 0) {
                ForEach(items.indices, id: \.self) { i in
                    if i > 0 {
                        Rectangle().fill(CSColor.divider).frame(width: 1).padding(.vertical, 2)
                    }
                    VStack(spacing: 1) {
                        // Prima il valore intero; se non ci sta, la forma corta. Mai i puntini.
                        ViewThatFits(in: .horizontal) {
                            statValue(items[i].value.text, size: size)
                            if let narrow = items[i].narrow {
                                statValue(narrow.text, size: size).minimumScaleFactor(11 / size)
                            }
                        }
                        Text(items[i].label)
                            .font(CSFont.micro)
                            .foregroundStyle(CSColor.inkSecondary)
                            .lineLimit(1).minimumScaleFactor(0.9)
                    }
                    .frame(maxWidth: .infinity)
                }
            }
            .fixedSize(horizontal: false, vertical: true)
        }
    }

    private func statValue(_ text: String, size: CGFloat) -> some View {
        Text(text)
            .font(CSFont.numeric(size)).monospacedDigit()
            .foregroundStyle(CSColor.ink)
            .lineLimit(1)
    }

    private func priceRow(_ price: ModelFacts.Value) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: CSSpace.xs) {
            Text("Listino da nuova")
                .font(CSFont.micro)
                .foregroundStyle(CSColor.inkSecondary)
                .lineLimit(1)
            Spacer(minLength: CSSpace.xs)
            Text(price.text)
                .font(CSFont.numeric(13)).monospacedDigit()
                .foregroundStyle(CSColor.ink)
                .lineLimit(1).minimumScaleFactor(11 / 13)
        }
        .padding(.horizontal, CSSpace.sm)
        .padding(.vertical, CSSpace.xs)
        .background(RoundedRectangle(cornerRadius: CSRadius.cardPhoto, style: .continuous).fill(CSColor.nested))
    }

    // MARK: - Piede

    private var footer: some View {
        HStack(spacing: CSSpace.xs) {
            if density == .full && !card.spottedArea.isEmpty {
                Label(card.spottedArea, systemImage: "mappin")
                    .font(CSFont.micro)
                    .foregroundStyle(CSColor.inkSecondary)
                    .lineLimit(1)
            }
            Spacer(minLength: 0)
            if isFavorite {
                Image(systemName: "heart.fill")
                    .font(CSFont.micro)
                    .foregroundStyle(CSColor.ink)
            }
            RarityBadge(rarity: card.rarity, compact: true)
        }
    }

    // MARK: - VoiceOver

    private var accessibilityLabelText: String {
        var parts = ["\(card.make) \(modelName)"]
        if let years = catalog?.years?.spoken ?? yearsText { parts.append(years) }
        parts.append(card.rarity.localizedName)
        if let segment = facts?.segmentLabel { parts.append(segment) }
        if !card.colorName.isEmpty { parts.append(card.localizedColor) }
        return parts.joined(separator: ", ")
    }

    /// Numeri e avvistamenti, letti dopo il nome.
    private func accessibilityValueText(_ facts: ModelFacts?) -> String {
        var parts = stats(facts).map { "\(String(localized: $0.label)) \($0.value.spoken)" }
        if let price = facts?.listPrice {
            parts.append(String(localized: "Listino da nuova \(price.spoken)"))
        }
        if copies > 1 { parts.append(String(localized: "Avvistata \(copies) volte")) }
        if isFavorite { parts.append(String(localized: "Preferita")) }
        if !card.spottedArea.isEmpty { parts.append(card.spottedArea) }
        return parts.joined(separator: ", ")
    }
}

// MARK: - Bordo e materiale per rarità

/// Bordo, foil e riflesso di una carta, per rarità. Si usa come `overlay` di una carta
/// con la stessa `shape`. `roll`/`pitch` sono già l'inclinazione effettiva (0 con
/// Riduci movimento); `compact` = solo bordo, niente foil né riflessi.
struct RarityFrame: View {
    let rarity: Rarity
    let shape: RoundedRectangle
    var roll: Double = 0
    var pitch: Double = 0
    var compact: Bool = false

    private var color: Color { rarity.color }
    private var finish: RarityFinish { rarity.finish }

    var body: some View {
        ZStack {
            foilLayer
            specularLayer
            borderLayer
        }
        .allowsHitTesting(false)
    }

    /// Foil: sul bordo (Epica) o su tutta la carta con iridescenza oro → rosa (Leggendaria).
    /// Mai in compact.
    @ViewBuilder private var foilLayer: some View {
        if !compact {
            switch finish {
            case .fullFoil:
                HolographicFoil(color: color, accent: rarity.foilAccent,
                                roll: roll, pitch: pitch, strength: 1, wash: 0.06)
                    .clipShape(shape)
            case .foilEdge:
                HolographicFoil(color: color, roll: roll, pitch: pitch, strength: 1.6)
                    .mask { shape.strokeBorder(lineWidth: 5) }
            case .matte, .metalEdge:
                EmptyView()
            }
        }
    }

    /// Riflesso speculare radiale tinto del colore della rarità, che segue l'inclinazione.
    @ViewBuilder private var specularLayer: some View {
        if !compact {
            GeometryReader { geo in
                let base: Double = switch finish {
                case .matte: 0.10
                case .metalEdge: 0.20
                case .foilEdge: 0.24
                case .fullFoil: 0.30
                }
                let level = base * (0.4 + min(1, (abs(roll) + abs(pitch)) / 0.8))
                RadialGradient(
                    colors: [color.opacity(level), .clear],
                    center: UnitPoint(x: 0.5 + roll * 0.35, y: 0.2 - pitch * 0.25),
                    startRadius: 0,
                    endRadius: max(geo.size.width, geo.size.height) * 0.55
                )
            }
            .clipShape(shape)
            .allowsHitTesting(false)
        }
    }

    /// Bordo: 1 pt tenue (opaca), 2 pt metallico con luce legata a `roll` (Rara, Leggendaria),
    /// 2 pt pieno sotto il foil (Epica). In `compact` (griglie) niente bordo pieno, che in
    /// fila sembra neon: 1,5 pt acceso in alto che si spegne verso il basso.
    @ViewBuilder private var borderLayer: some View {
        if finish == .matte {
            // Più deciso del vecchio 35%: la carta grigio chiaro si stacca dal fondo avorio.
            shape.strokeBorder(color.opacity(0.8), lineWidth: 1)
        } else if compact {
            shape.strokeBorder(
                LinearGradient(colors: [color.opacity(0.7), color.opacity(0.15)],
                               startPoint: .top, endPoint: .bottom),
                lineWidth: 1.5
            )
        } else if finish == .foilEdge {
            shape.strokeBorder(color, lineWidth: 2)
        } else {
            let highlight = min(0.9, max(0.1, 0.5 + roll * 0.4))
            shape.strokeBorder(
                LinearGradient(
                    stops: [
                        .init(color: rarity.edgeShade, location: 0),
                        .init(color: rarity.edgeHighlight, location: highlight),
                        .init(color: rarity.edgeShade, location: 1)
                    ],
                    startPoint: .topLeading, endPoint: .bottomTrailing
                ),
                lineWidth: 2
            )
        }
    }
}

#Preview("Carte") {
    ScrollView {
        VStack(spacing: 24) {
            SpotCardView(card: SpotCard.sample[0], roll: 0.4, copies: 3)
                .frame(width: 280)
            HStack(spacing: 10) {
                SpotCardView(card: SpotCard.sample[1], density: .medium, compact: true, copies: 2)
                SpotCardView(card: SpotCard.sample[2], density: .medium, compact: true)
            }
            HStack(spacing: 10) {
                ForEach(SpotCard.sample.prefix(3)) {
                    SpotCardView(card: $0, density: .small, compact: true)
                }
            }
        }
        .padding(24)
    }
    .background(CSColor.panel)
}
