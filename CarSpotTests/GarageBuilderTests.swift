import Foundation
import Testing
@testable import CarSpot

struct GarageBuilderTests {
    private let now = Date(timeIntervalSince1970: 1_800_000_000)

    private func card(_ make: String, _ model: String, _ rarity: Rarity = .comune,
                      daysAgo: Double = 0, favorite: Bool = false) -> GarageCard {
        GarageCard(id: UUID(), make: make, model: model, year: 2020, rarity: rarity,
                   capturedAt: now.addingTimeInterval(-daysAgo * 86_400), isFavorite: favorite)
    }

    private func details(price: Int?) -> CatalogModelDetails {
        CatalogModelDetails(
            modelId: "m", segment: nil, powertrains: [], powerKwMin: nil, powerKwMax: nil,
            topSpeedKmh: nil, accelerationS: nil, lengthMm: nil, weightKg: nil, seats: nil,
            priceEurFrom: price, unitsBuilt: nil, designer: nil, builtIn: [], generations: [],
            descriptionIt: nil, descriptionEn: nil, funFactIt: nil, funFactEn: nil,
            dataQuality: "verified", updatedAt: now)
    }

    @Test func groupsCopiesOfTheSameModelAndShowsTheRarest() throws {
        let rare = card("Fiat", "Panda", .rara, daysAgo: 5)
        let cards = [card("Fiat", "Panda", .comune, daysAgo: 1), rare, card(" fiat ", "panda", daysAgo: 3),
                     card("Lancia", "Delta")]
        let entries = GarageBuilder.entries(cards: cards) { _ in nil }

        #expect(entries.count == 2)
        let panda = try #require(entries.first { $0.model == "Panda" })
        #expect(panda.id == rare.id)
        #expect(panda.sightings == 3)
        #expect(panda.cardIDs.count == 3)
        #expect(panda.lastSpotted == now.addingTimeInterval(-86_400))
    }

    @Test func favoriteOnOneCopyMarksTheModel() {
        let entries = GarageBuilder.entries(cards: [card("Fiat", "Panda"), card("Fiat", "Panda", favorite: true),
                                                    card("Lancia", "Delta")]) { _ in nil }
        let favorites = GarageBuilder.visible(entries, favoritesOnly: true, rarity: nil, sort: .recent)
        #expect(favorites.map(\.model) == ["Panda"])
    }

    @Test func filtersByRarityAndSortsByRarityThenRecency() {
        let entries = GarageBuilder.entries(cards: [
            card("A", "Uno", .comune, daysAgo: 0),
            card("B", "Due", .leggendaria, daysAgo: 9),
            card("C", "Tre", .rara, daysAgo: 2),
            card("D", "Quattro", .rara, daysAgo: 1)
        ]) { _ in nil }

        let byRarity = GarageBuilder.visible(entries, favoritesOnly: false, rarity: nil, sort: .rarity)
        #expect(byRarity.map(\.model) == ["Due", "Quattro", "Tre", "Uno"])

        let rare = GarageBuilder.visible(entries, favoritesOnly: false, rarity: .rara, sort: .name)
        #expect(rare.map(\.model) == ["Tre", "Quattro"])

        #expect(GarageBuilder.rarityCounts(entries) == [.comune: 1, .rara: 2, .leggendaria: 1])
    }

    @Test func priceSortPutsUnknownPricesLastAndSumsOnlyKnownOnes() {
        let prices = ["Uno": 20_000, "Due": 90_000]
        let entries = GarageBuilder.entries(cards: [card("A", "Uno"), card("B", "Due"), card("C", "Tre")]) {
            prices[$0.model].map {
                CardCatalogInfo(modelId: "m", name: "m", yearStart: nil, yearEnd: nil, image: nil,
                                bodyType: .berlina, details: self.details(price: $0))
            }
        }
        let sorted = GarageBuilder.visible(entries, favoritesOnly: false, rarity: nil, sort: .price)
        #expect(sorted.map(\.model) == ["Due", "Uno", "Tre"])

        let value = GarageBuilder.listValue(entries)
        #expect(value.total == 110_000)
        #expect(value.priced == 2)
    }

    @Test func emptyGarage() {
        let entries = GarageBuilder.entries(cards: []) { _ in nil }
        #expect(entries.isEmpty)
        #expect(GarageBuilder.listValue(entries).priced == 0)
    }
}
