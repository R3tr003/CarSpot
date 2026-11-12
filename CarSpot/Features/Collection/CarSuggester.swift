import Foundation

/// Un'auto da cercare, con il motivo per cui è consigliata.
struct CarSuggestion: Identifiable, Sendable, Hashable {
    /// Id del modello del catalogo.
    let id: String
    let makeName: String
    let name: String
    let bodyType: BodyType
    let rarity: Rarity
    let image: CatalogImage?
    /// PE della prima copia (quelli della rarità).
    let xp: Int
    /// `popularity` del catalogo (5–65): quanto è facile vederla in giro.
    let popularity: Int
}

/// Le due righe in testa all'album.
struct CarSuggestions: Sendable, Equatable {
    /// "Valgono di più": PE della rarità × probabilità di vederla.
    var valuable: [CarSuggestion] = []
    /// "Facili da trovare": le più diffuse, non già tra quelle che valgono di più.
    var easy: [CarSuggestion] = []

    var isEmpty: Bool { valuable.isEmpty && easy.isEmpty }
}

/// Consigli deterministici: niente dati di zona (il catalogo non li ha), solo rarità e
/// `popularity` globale. Esclude i modelli già nel Garage; a parità vince l'id.
enum CarSuggester {
    static let limit = 8

    static func suggest(index: CatalogIndex, isFound: (String) -> Bool, limit: Int = limit) -> CarSuggestions {
        var pool: [CarSuggestion] = []
        for make in index.makes {
            for model in index.models(ofMake: make.id) where !isFound(model.id) {
                let base = index.baseVariant(ofModel: model.id)
                let rarity = base.map { index.catalogRarity(of: $0) } ?? .comune
                pool.append(CarSuggestion(
                    id: model.id, makeName: make.name, name: index.displayName(of: model),
                    bodyType: model.bodyType, rarity: rarity, image: base?.image,
                    xp: rarity.xpReward, popularity: model.popularity
                ))
            }
        }

        let valuable = Array(pool.sorted {
            let a = $0.xp * $0.popularity, b = $1.xp * $1.popularity
            return a != b ? a > b : $0.id < $1.id
        }.prefix(limit))
        let taken = Set(valuable.map(\.id))
        let easy = Array(pool.filter { !taken.contains($0.id) }.sorted {
            $0.popularity != $1.popularity ? $0.popularity > $1.popularity : $0.id < $1.id
        }.prefix(limit))
        return CarSuggestions(valuable: valuable, easy: easy)
    }
}
