import SwiftUI

/// Ricerca nel catalogo per la scelta manuale: i modelli più popolari prima.
enum ManualModelSearch {
    static let limit = 50

    static func results(in index: CatalogIndex, query: String) -> [CatalogModel] {
        let terms = index.terms(for: query)
        guard !terms.isEmpty else { return [] }
        return index.makes
            .flatMap { index.models(ofMake: $0.id) }
            .filter { index.matches(model: $0, terms: terms) }
            .sorted { ($0.popularity, $1.name) > ($1.popularity, $0.name) }   // popolarità ↓, nome ↑
            .prefix(limit)
            .map { $0 }
    }

    /// A ricerca vuota: i modelli che il motore aveva in classifica, i più probabili prima.
    static func suggestions(in index: CatalogIndex, ranking: [String: Int], limit: Int = 8) -> [CatalogModel] {
        ranking
            .compactMap { id, rank in index.model(id: id).map { (rank, $0) } }
            .sorted { ($0.0, -$0.1.popularity, $0.1.name) < ($1.0, -$1.1.popularity, $1.1.name) }
            .prefix(limit)
            .map(\.1)
    }

    /// Metà del periodo di produzione, se noto per intero (come il riconoscimento on-device).
    static func yearEstimate(_ model: CatalogModel) -> Int? {
        guard let start = model.yearStart, let end = model.yearEnd else { return nil }
        return (start + end) / 2
    }
}

/// "Nessuna di queste": l'utente cerca il modello nel catalogo, conferma (doppio controllo) e
/// la foto va in verifica. Niente carta né punti finché la verifica non dà l'ok.
struct ManualModelPicker: View {
    /// Classifica del motore (`RecognitionResult.familyRank`): a che posto era l'auto scelta.
    var engineRanking: [String: Int] = [:]
    /// Marca, modello, id del catalogo, anno stimato.
    let onConfirm: (String, String, String, Int?) -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var query = ""
    @State private var pending: CatalogModel?
    // Metriche della ricerca: modifiche al testo e tempo dall'apertura alla scelta.
    @State private var openedAt = Date.now
    @State private var queryEdits = 0
    /// Risultati calcolati una volta per testo (non a ogni ridisegno) e il testo a cui si riferiscono.
    @State private var results: [CatalogModel] = []
    @State private var searchedQuery = ""
    @State private var suggested: [CatalogModel] = []
    @FocusState private var searchFocused: Bool
    private var store: CatalogStore { CatalogStore.shared }

    var body: some View {
        NavigationStack {
            List {
                if let index = store.index {
                    if query.isEmpty && !suggested.isEmpty {
                        Section("Suggeriti") {
                            ForEach(suggested) { model in
                                Button { pending = model } label: { row(model, index: index) }
                                    .buttonStyle(.plain)
                            }
                        }
                    }
                    ForEach(results) { model in
                        Button { pending = model } label: { row(model, index: index) }
                            .buttonStyle(.plain)
                    }
                    // Solo a ricerca aggiornata: niente "nessun modello" per un frame mentre scrivi.
                    if results.isEmpty && suggested.isEmpty && searchedQuery == query {
                        Text(query.isEmpty ? "Cerca marca e modello dell'auto che hai fotografato."
                                           : "Nessun modello trovato.")
                            .font(CSFont.body(15))
                            .foregroundStyle(CSColor.inkSecondary)
                    }
                } else {
                    ProgressView().frame(maxWidth: .infinity)
                }
            }
            .searchable(text: $query, placement: .navigationBarDrawer(displayMode: .always),
                        prompt: "Es. Ferrari SF90")
            .searchFocused($searchFocused)
            .navigationTitle("Scegli il modello")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Annulla", role: .cancel) { dismiss() }
                }
            }
            .onChange(of: query) { _, new in if !new.isEmpty { queryEdits += 1 } }
            .task(id: "\(query)|\(store.index?.modelCount ?? -1)") {
                guard let index = store.index else { return }
                results = ManualModelSearch.results(in: index, query: query)
                suggested = query.isEmpty
                    ? ManualModelSearch.suggestions(in: index, ranking: engineRanking) : []
                searchedQuery = query
            }
            .onChange(of: pending) { _, model in
                guard let model, let index = store.index else { return }
                AppServices.analytics.track(.manualModelSelected(
                    make: index.make(id: model.makeId)?.name ?? "", rankInEngine: engineRanking[model.id],
                    queryLength: query.count, searches: queryEdits,
                    resultsCount: results.count,
                    timeToPickMs: Int(Date.now.timeIntervalSince(openedAt) * 1000)))
            }
            .alert("Inviare in verifica?", isPresented: isConfirming, presenting: pending) { model in
                Button("Invia in verifica") {
                    AppServices.analytics.track(.manualConfirm(confirmed: true))
                    let make = store.index?.make(id: model.makeId)?.name ?? ""
                    onConfirm(make, model.name, model.id, ManualModelSearch.yearEstimate(model))
                    dismiss()
                }
                Button("Annulla", role: .cancel) {
                    AppServices.analytics.track(.manualConfirm(confirmed: false))
                }
            } message: { model in
                Text("\(title(of: model)): la carta e i punti arrivano solo se la verifica conferma il modello.")
            }
        }
        .task {
            // Tastiera pronta: il focus si prende a sheet aperta (subito non attecchisce).
            try? await Task.sleep(for: .milliseconds(350))
            searchFocused = true
            await store.load()
        }
    }

    private var isConfirming: Binding<Bool> {
        Binding(get: { pending != nil }, set: { if !$0 { pending = nil } })
    }

    private func title(of model: CatalogModel) -> String {
        let make = store.index?.make(id: model.makeId)?.name ?? ""
        let name = store.index?.displayName(of: model) ?? model.name
        return "\(make) \(name)"
    }

    /// Periodo di produzione ("1992–2005", "dal 2019"), come sulle carte; niente se non si sa.
    @ViewBuilder private func years(of model: CatalogModel) -> some View {
        if let years = ModelFacts.years(start: model.yearStart, end: model.yearEnd) {
            Text(verbatim: years.text).accessibilityLabel(years.spoken)
        }
    }

    private func row(_ model: CatalogModel, index: CatalogIndex) -> some View {
        VStack(alignment: .leading, spacing: CSSpace.xxs) {
            Text(index.make(id: model.makeId)?.name ?? "")
                .font(CSFont.caption(12)).foregroundStyle(CSColor.inkSecondary)
            HStack(alignment: .firstTextBaseline, spacing: CSSpace.sm) {
                Text(index.displayName(of: model))
                    .font(CSFont.body(16)).foregroundStyle(CSColor.ink)
                Spacer(minLength: 0)
                years(of: model)
                    .font(CSFont.caption(13)).monospacedDigit()
                    .foregroundStyle(CSColor.inkSecondary)
            }
        }
        .frame(maxWidth: .infinity, minHeight: CSSize.minTap, alignment: .leading)
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isButton)
    }
}
