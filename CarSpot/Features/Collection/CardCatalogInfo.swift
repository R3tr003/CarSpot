import Foundation

/// Quello che il catalogo sa della carta: nome, periodo, immagine scontornata e scheda.
/// Le carte del Garage, l'album e il reveal mostrano questa immagine, mai la foto dell'utente.
struct CardCatalogInfo: Sendable, Hashable {
    let modelId: String
    /// Nome della versione del catalogo; se la versione non è nota, quello scritto sulla carta.
    let name: String
    let yearStart: Int?
    let yearEnd: Int?
    /// Immagine della versione, altrimenti quella della versione base; nil = sagoma di ripiego.
    let image: CatalogImage?
    let bodyType: BodyType
    let details: CatalogModelDetails?

    /// Periodo di produzione ("2007–2012", "dal 1999"): mai l'anno della cattura.
    var years: ModelFacts.Value? { ModelFacts.years(start: yearStart, end: yearEnd) }

    /// Abbina la carta al catalogo; nil se è fuori catalogo (o il modello è stato tolto).
    static func resolve(make: String, model: String, year: Int, matcher: CatalogMatcher) -> CardCatalogInfo? {
        let index = matcher.index
        let variant: CatalogVariant?
        let modelId: String
        switch matcher.match(make: make, model: model, year: year) {
        case .variant(let id):
            guard let v = index.variant(id: id) else { return nil }
            variant = v
            modelId = v.modelId
        case .otherVersion(let id):
            variant = nil
            modelId = id
        case .unmatched:
            return nil
        }
        guard let catalogModel = index.model(id: modelId) else { return nil }
        let base = index.baseVariant(ofModel: modelId)
        return CardCatalogInfo(
            modelId: modelId,
            name: variant?.name ?? model,
            yearStart: variant?.yearStart ?? catalogModel.yearStart,
            // Una versione finisce al più tardi con il modello.
            yearEnd: variant?.yearEnd ?? catalogModel.yearEnd,
            image: variant?.image ?? base?.image,
            bodyType: catalogModel.bodyType,
            details: index.detailsOrSample(ofModel: modelId)
        )
    }
}
