import Testing
import Foundation
@testable import CarSpot

/// Unione delle novità remote nello snapshot.
struct CatalogMergeTests {
    @Test func mergeUpsertERimozione() throws {
        let base = TestCatalog.snapshot
        let later = TestCatalog.date.addingTimeInterval(3_600)

        // Una versione aggiornata (nuovo nome), una cancellata, un modello nuovo con la sua base.
        let gti = try #require(base.variants.first { $0.id == "volkswagen-golf-gti" })
        let renamed = CatalogVariant(id: gti.id, modelId: gti.modelId, name: "Golf GTI Clubsport", isBase: false,
                                     yearStart: gti.yearStart, yearEnd: nil, aliases: [], updatedAt: later, image: nil)
        let newModel = TestCatalog.model("fiat-tipo", "fiat", "Tipo", .berlina, 2016)
        let newBase = TestCatalog.variant("fiat-tipo", "fiat-tipo", "Tipo", base: true, 2016)

        let changes = CatalogChanges(
            models: [newModel], variants: [renamed, newBase],
            deletedVariantIds: ["volkswagen-golf-r"]
        )
        let merged = base.merging(changes)

        #expect(merged.variants.first { $0.id == "volkswagen-golf-gti" }?.name == "Golf GTI Clubsport")
        #expect(!merged.variants.contains { $0.id == "volkswagen-golf-r" })
        #expect(merged.models.contains { $0.id == "fiat-tipo" })
        #expect(merged.variants.contains { $0.id == "fiat-tipo" })
        #expect(merged.variants.count == base.variants.count + 1 - 1)
        #expect(merged.models.count == base.models.count + 1)
        #expect(merged.makes == base.makes)
        #expect(merged.newestUpdate == later)

        // L'indice riflette l'unione.
        let index = CatalogIndex(merged)
        #expect(index.variants(ofModel: "volkswagen-golf").map(\.id) == ["volkswagen-golf", "volkswagen-golf-gti"])
        #expect(index.models(ofMake: "fiat").contains { $0.id == "fiat-tipo" })
    }

    @Test func nessunaNovitaNonCambiaNiente() {
        let base = TestCatalog.snapshot
        #expect(CatalogChanges().isEmpty)
        #expect(base.merging(CatalogChanges()) == base)
    }

    @Test func marcaCancellataSparisceDallIndice() {
        let merged = TestCatalog.snapshot.merging(CatalogChanges(deletedMakeIds: ["ferrari"]))
        let index = CatalogIndex(merged)
        #expect(!index.makes.contains { $0.id == "ferrari" })
        // I modelli senza marca non entrano nell'indice.
        #expect(index.model(id: "ferrari-f8") == nil)
        #expect(index.modelCount == TestCatalog.index.modelCount - 2)
    }

    @Test func schedeUpsertERimozioneColModello() throws {
        let base = TestCatalog.snapshot
        let later = TestCatalog.date.addingTimeInterval(7_200)
        func details(_ id: String, _ text: String, _ date: Date) -> CatalogModelDetails {
            CatalogModelDetails(modelId: id, segment: .c, powertrains: [.petrol], powerKwMin: nil, powerKwMax: nil,
                                topSpeedKmh: nil, accelerationS: nil, lengthMm: 4284, weightKg: nil, seats: nil,
                                priceEurFrom: nil, unitsBuilt: nil, designer: nil, builtIn: ["DE"], generations: [],
                                descriptionIt: text, descriptionEn: nil, funFactIt: nil, funFactEn: nil,
                                dataQuality: "verified", updatedAt: date)
        }

        let added = base.merging(CatalogChanges(details: [details("volkswagen-golf", "Prima", TestCatalog.date),
                                                          details("ferrari-f8", "F8", TestCatalog.date)]))
        #expect(added.details?.count == 2)

        let updated = added.merging(CatalogChanges(details: [details("volkswagen-golf", "Dopo", later)]))
        #expect(updated.details?.count == 2)
        #expect(CatalogIndex(updated).details(ofModel: "volkswagen-golf")?.descriptionIt == "Dopo")
        #expect(updated.newestUpdate == later)

        // La scheda sparisce col suo modello; senza schede né novità resta nil.
        let removed = updated.merging(CatalogChanges(deletedModelIds: ["ferrari-f8"]))
        #expect(removed.details?.map(\.modelId) == ["volkswagen-golf"])
        #expect(base.merging(CatalogChanges(deletedModelIds: ["ferrari-f8"])).details == nil)
    }
}
