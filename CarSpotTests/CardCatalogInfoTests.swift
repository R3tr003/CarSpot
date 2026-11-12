import Foundation
import Testing
@testable import CarSpot

/// Immagine e dati del catalogo sulla carta: mai la foto, sagoma se manca l'immagine.
struct CardCatalogInfoTests {
    private let matcher = TestCatalog.matcher

    private func info(_ make: String, _ model: String, _ year: Int = 2020) -> CardCatalogInfo? {
        CardCatalogInfo.resolve(make: make, model: model, year: year, matcher: matcher)
    }

    @Test func baseVariantUsesItsOwnImage() throws {
        let golf = try #require(info("Volkswagen", "Golf"))
        #expect(golf.modelId == "volkswagen-golf")
        #expect(golf.image?.path == "x/volkswagen-golf.webp")
        #expect(golf.name == "Golf")
    }

    @Test func variantWithoutImageFallsBackToTheBaseImage() throws {
        let gti = try #require(info("VW", "Golf GTI"))
        #expect(gti.name == "Golf GTI")
        #expect(gti.image?.path == "x/volkswagen-golf.webp")
        #expect(gti.yearStart == 1976)
        #expect(gti.yearEnd == nil)
    }

    @Test func unknownVersionKeepsTheCardNameAndUsesTheBaseImage() throws {
        let other = try #require(info("Volkswagen", "Golf Variant 1.6 TDI"))
        #expect(other.modelId == "volkswagen-golf")
        #expect(other.name == "Golf Variant 1.6 TDI")
        #expect(other.image?.path == "x/volkswagen-golf.webp")
        #expect(other.yearStart == 1974)
    }

    @Test func modelWithoutAnyImageGivesNoImage() throws {
        let c3 = try #require(info("Citroën", "C3"))
        #expect(c3.image == nil)
        #expect(c3.bodyType == .utilitaria)
    }

    @Test func yearsComeFromTheCatalogNotTheCapture() throws {
        // La carta dice 2026 (anno della cattura): conta il periodo del modello.
        let f8 = try #require(info("Ferrari", "F8 Tributo", 2026))
        #expect(f8.years?.text == "2019–2023")
    }

    @Test func outOfCatalogHasNoInfo() {
        #expect(info("Fiat", "Zzz") == nil)
        #expect(info("Marca Ignota", "X") == nil)
    }
}

/// Numeri della carta: intervallo fra le versioni, mai solo il massimo.
struct CardHorsepowerTests {
    private func facts(min: Int?, max: Int?) -> ModelFacts {
        ModelFacts(CatalogModelDetails(
            modelId: "m", segment: nil, powertrains: [], powerKwMin: min, powerKwMax: max,
            topSpeedKmh: nil, accelerationS: nil, lengthMm: nil, weightKg: nil, seats: nil,
            priceEurFrom: nil, unitsBuilt: nil, designer: nil, builtIn: [], generations: [],
            descriptionIt: nil, descriptionEn: nil, funFactIt: nil, funFactEn: nil,
            dataQuality: "verified", updatedAt: .now))
    }

    @Test func rangeShowsBothEndsAndNarrowFormStartsFromTheMinimum() throws {
        // Yaris: 48–206 kW = 65–280 CV, non "280 CV".
        let hp = try #require(facts(min: 48, max: 206).cardHorsepower)
        #expect(hp.range.text.contains("65"))
        #expect(hp.range.text.contains("280"))
        #expect(hp.from.text.contains("65"))
        #expect(!hp.from.text.contains("280"))
    }

    @Test func singleEngineIsOneNumber() throws {
        let hp = try #require(facts(min: 380, max: 380).cardHorsepower)
        #expect(hp.range.text == hp.from.text)
        #expect(hp.range.text.contains("517"))
        #expect(facts(min: nil, max: nil).cardHorsepower == nil)
    }
}
