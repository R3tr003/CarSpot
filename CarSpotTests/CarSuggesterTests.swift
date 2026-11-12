import Foundation
import Testing
@testable import CarSpot

/// Consigliate dell'album: PE × diffusione, poi le più diffuse; mai quelle già nel Garage.
struct CarSuggesterTests {
    private let index = TestCatalog.index

    @Test func valuableRanksByRewardTimesPopularity() {
        let result = CarSuggester.suggest(index: index, isFound: { _ in false })
        // Ferrari (almeno Epica) diffusa quanto una 500 vale più di qualunque comune.
        #expect(result.valuable.first?.id == "ferrari-250-gto")
        let scores = result.valuable.map { $0.xp * $0.popularity }
        #expect(scores == scores.sorted(by: >))
        #expect(result.valuable.allSatisfy { $0.xp == $0.rarity.xpReward })
    }

    @Test func easyRowIsByPopularityAndNeverRepeatsTheFirstRow() {
        let result = CarSuggester.suggest(index: index, isFound: { _ in false }, limit: 3)
        #expect(result.valuable.count == 3)
        #expect(result.easy.count == 3)
        let pops = result.easy.map(\.popularity)
        #expect(pops == pops.sorted(by: >))
        #expect(Set(result.valuable.map(\.id)).isDisjoint(with: result.easy.map(\.id)))
    }

    @Test func excludesModelsAlreadyFound() {
        let found: Set<String> = ["ferrari-250-gto", "volkswagen-golf"]
        let result = CarSuggester.suggest(index: index, isFound: { found.contains($0) })
        let ids = result.valuable.map(\.id) + result.easy.map(\.id)
        #expect(ids.allSatisfy { !found.contains($0) })
    }

    @Test func isDeterministicAndEmptyWhenEverythingIsFound() {
        let a = CarSuggester.suggest(index: index, isFound: { _ in false })
        let b = CarSuggester.suggest(index: index, isFound: { _ in false })
        #expect(a == b)
        #expect(CarSuggester.suggest(index: index, isFound: { _ in true }).isEmpty)
    }
}
