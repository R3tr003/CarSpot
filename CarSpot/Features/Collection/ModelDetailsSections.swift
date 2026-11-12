import SwiftUI

// Sezioni della scheda di un modello (`CatalogModelDetails`): ognuna sparisce se non ha dati.

/// Gruppo di righe etichetta/valore con titolo facoltativo.
struct FactsGroup: View {
    var title: LocalizedStringKey?
    let lines: [ModelFacts.Line]

    var body: some View {
        if !lines.isEmpty {
            Surface(.group) {
                VStack(alignment: .leading, spacing: CSSpace.md) {
                    if let title { Text(title).eyebrow().accessibilityAddTraits(.isHeader) }
                    ForEach(lines.indices, id: \.self) { i in
                        if i > 0 { SurfaceDivider() }
                        row(lines[i])
                    }
                }
            }
        }
    }

    @ViewBuilder private func row(_ line: ModelFacts.Line) -> some View {
        if line.tags.isEmpty {
            FactRow(line.label, value: line.value.text, spoken: line.value.spoken)
        } else {
            FactRow(line.label, spoken: line.value.spoken) { TagChips(tags: line.tags) }
        }
    }
}

/// Testo con titolo: "In breve", "Curiosità".
struct FactsTextGroup: View {
    let title: LocalizedStringKey
    let text: String

    var body: some View {
        Surface(.group) {
            VStack(alignment: .leading, spacing: CSSpace.sm) {
                Text(title).eyebrow().accessibilityAddTraits(.isHeader)
                Text(text)
                    .font(CSFont.body(16))
                    .foregroundStyle(CSColor.ink)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }
}

/// Nota discreta sotto i dati stimati.
struct EstimatedDataNote: View {
    var body: some View {
        Label("Alcuni dati sono stime e potrebbero non essere esatti.", systemImage: "info.circle")
            .font(CSFont.caption(12))
            .foregroundStyle(CSColor.inkSecondary)
            .padding(.horizontal, CSSpace.md)
            .frame(maxWidth: .infinity, alignment: .leading)
    }
}

// MARK: - Generazioni

/// Timeline sobria: un pallino per generazione su un filo verticale; quelle delle tue carte
/// hanno il pallino nel colore del giocatore e la pillola "La tua".
struct GenerationsGroup: View {
    let lines: [ModelFacts.GenerationLine]
    var owned: Set<Int> = []

    var body: some View {
        if !lines.isEmpty {
            Surface(.group, padding: nil) {
                VStack(alignment: .leading, spacing: 0) {
                    Text("Generazioni").eyebrow()
                        .accessibilityAddTraits(.isHeader)
                        .padding(.horizontal, CSSpace.md).padding(.top, CSSpace.md).padding(.bottom, CSSpace.xs)
                    ForEach(lines) { line in
                        GenerationRow(line: line, isOwned: owned.contains(line.id),
                                      isFirst: line.id == lines.first?.id, isLast: line.id == lines.last?.id)
                    }
                }
                .padding(.bottom, CSSpace.xs)
            }
        }
    }
}

private struct GenerationRow: View {
    let line: ModelFacts.GenerationLine
    let isOwned: Bool
    let isFirst: Bool
    let isLast: Bool

    /// Centro del pallino sulla prima riga di testo: scala con Dynamic Type.
    @ScaledMetric(relativeTo: .callout) private var dotTop: CGFloat = 10.5

    private enum Metrics {
        static let dot: CGFloat = 9
        static let rail: CGFloat = 1
    }

    var body: some View {
        HStack(alignment: .top, spacing: CSSpace.sm) {
            rail
            content.padding(.vertical, CSSpace.sm)
        }
        .padding(.horizontal, CSSpace.md)
        .fixedSize(horizontal: false, vertical: true)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(spoken)
    }

    /// Filo che unisce i pallini: niente sopra il primo, niente sotto l'ultimo.
    private var rail: some View {
        VStack(spacing: 0) {
            Rectangle().fill(isFirst ? .clear : CSColor.divider)
                .frame(width: Metrics.rail, height: CSSpace.sm + dotTop - Metrics.dot / 2)
            Circle()
                .fill(isOwned ? CSColor.accent : CSColor.inkTertiary)
                .frame(width: Metrics.dot, height: Metrics.dot)
            Rectangle().fill(isLast ? .clear : CSColor.divider)
                .frame(width: Metrics.rail)
                .frame(maxHeight: .infinity)
        }
        .frame(width: Metrics.dot)
    }

    private var content: some View {
        ViewThatFits(in: .horizontal) {
            HStack(alignment: .firstTextBaseline) {
                names
                Spacer(minLength: CSSpace.sm)
                years
            }
            VStack(alignment: .leading, spacing: CSSpace.xxs) {
                names
                years
            }
        }
    }

    private var names: some View {
        VStack(alignment: .leading, spacing: CSSpace.xxs) {
            HStack(spacing: CSSpace.xs) {
                Text(line.name).font(CSFont.body(16)).foregroundStyle(CSColor.ink)
                if isOwned { CountPill("La tua", fill: CSColor.accent, textColor: CSColor.inkInverse) }
            }
            if let code = line.code, !code.isEmpty {
                Text(code).font(CSFont.caption(12)).foregroundStyle(CSColor.inkSecondary)
            }
        }
    }

    @ViewBuilder private var years: some View {
        if let years = line.years {
            Text(years.text).font(CSFont.body(15)).monospacedDigit().foregroundStyle(CSColor.inkSecondary)
        }
    }

    private var spoken: String {
        var parts = [line.name]
        if let code = line.code, !code.isEmpty { parts.append(String(localized: "codice \(code)")) }
        if let years = line.years { parts.append(years.spoken) }
        if isOwned { parts.append(String(localized: "la tua carta")) }
        return parts.joined(separator: ", ")
    }
}

// MARK: - Estratto per la carta

/// Estratto della scheda sotto una carta catturata: generazione della carta, potenza, 0-100
/// e rimando alla scheda completa del modello.
struct ModelExcerpt: View, Equatable {
    let modelId: String
    let details: CatalogModelDetails?
    /// Anno stimato della carta, per trovarne la generazione (nil = non noto).
    let year: Int?
    /// Falso quando si arriva già dalla scheda del modello.
    let showsLink: Bool

    var body: some View {
        let lines = self.lines
        if !lines.isEmpty || showsLink {
            Surface(.group) {
                VStack(alignment: .leading, spacing: CSSpace.md) {
                    Text("Il modello").eyebrow().accessibilityAddTraits(.isHeader)
                    ForEach(lines.indices, id: \.self) { i in
                        if i > 0 { SurfaceDivider() }
                        FactRow(lines[i].label, value: lines[i].value.text, spoken: lines[i].value.spoken)
                    }
                    if showsLink {
                        if !lines.isEmpty { SurfaceDivider() }
                        NavigationLink {
                            ModelDetailView(modelId: modelId)
                        } label: {
                            HStack {
                                Text("Scheda del modello").font(CSFont.body(16)).foregroundStyle(CSColor.ink)
                                Spacer(minLength: CSSpace.sm)
                                Image(systemName: "chevron.right")
                                    .font(CSFont.caption(13)).foregroundStyle(CSColor.inkSecondary)
                                    .accessibilityHidden(true)
                            }
                            .frame(maxWidth: .infinity, minHeight: CSSize.minTap, alignment: .leading)
                            .contentShape(.rect)
                        }
                        .buttonStyle(CSPressStyle())
                    }
                }
            }
        }
    }

    private var lines: [ModelFacts.Line] {
        guard let details else { return [] }
        let facts = ModelFacts(details)
        var lines: [ModelFacts.Line] = []
        if let year, let generation = facts.generation(containing: year) {
            let text = [generation.name, generation.years?.text].compactMap { $0 }.joined(separator: " · ")
            let spoken = [generation.name, generation.years?.spoken].compactMap { $0 }.joined(separator: ", ")
            lines.append(.init(label: "Generazione", value: .init(text: text, spoken: spoken)))
        }
        if let power = facts.power { lines.append(.init(label: "Potenza", value: power)) }
        if let acceleration = facts.acceleration { lines.append(.init(label: "0–100 km/h", value: acceleration)) }
        return lines
    }
}

// MARK: - Preview

#if DEBUG
#Preview("Scheda completa") {
    let facts = ModelFacts(CatalogModelDetails.samples(modelId: "preview")[0])
    return ScrollView {
        VStack(spacing: CSSpace.xl) {
            KPIStrip(facts.headline)
            if let text = facts.description { FactsTextGroup(title: "In breve", text: text) }
            VStack(spacing: CSSpace.xs) {
                FactsGroup(title: "Dati tecnici", lines: facts.technical(bodyType: .utilitaria))
                EstimatedDataNote()
            }
            GenerationsGroup(lines: facts.generations, owned: facts.generationIDs(containing: [2015]))
            if let text = facts.funFact { FactsTextGroup(title: "Curiosità", text: text) }
            FactsGroup(title: "Origine", lines: facts.origin)
        }
        .padding(CSSpace.lg)
    }
    .background(CSColor.panel)
    .preferredColorScheme(.dark)
}

#Preview("Estratto carta") {
    NavigationStack {
        ScrollView {
            VStack(spacing: CSSpace.xl) {
                ModelExcerpt(modelId: "preview", details: CatalogModelDetails.samples(modelId: "preview")[0],
                             year: 2021, showsLink: true)
                ModelExcerpt(modelId: "preview", details: nil, year: 2021, showsLink: true)
            }
            .padding(CSSpace.lg)
        }
        .background(CSColor.panel)
    }
    .preferredColorScheme(.dark)
}
#endif
