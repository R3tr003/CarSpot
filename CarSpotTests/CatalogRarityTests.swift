import Foundation
import Testing
@testable import CarSpot

/// Rarità decisa nel catalogo: vince sempre sulle regole dell'app.
struct CatalogRarityTests {
    @Test func decidedRarityWinsOverTheRules() throws {
        let base = TestCatalog.snapshot
        // La Panda per le regole è Comune: nel catalogo qualcuno l'ha decisa Epica.
        let variants = base.variants.map { v in
            guard v.id == "fiat-panda" else { return v }
            var decided = v
            decided.rarity = .epica
            return decided
        }
        let index = CatalogIndex(CatalogSnapshot(version: base.version, generatedAt: base.generatedAt,
                                                 imageBaseURL: base.imageBaseURL, makes: base.makes,
                                                 models: base.models, variants: variants))
        let panda = try #require(index.variant(id: "fiat-panda"))
        #expect(index.catalogRarity(of: panda) == .epica)
        // Senza valore deciso (snapshot vecchio) restano le regole.
        let c3 = try #require(index.variant(id: "citroen-c3"))
        #expect(index.catalogRarity(of: c3) == .comune)
    }
}
