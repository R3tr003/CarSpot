import Testing
import Foundation
@testable import CarSpot

/// Scelta manuale e verifica: ricerca nel catalogo, forma della richiesta, cosa resta in lista.
struct CardReviewTests {
    private let index = TestCatalog.index

    private func review(_ status: CardReview.Status, daysAgo: Double = 0) -> CardReview {
        let id = UUID()
        var r = CardReview(
            id: id, ownerId: "user_1", make: "Ferrari", model: "F8 Tributo", catalogModelId: "ferrari-f8",
            year: 2021, rarity: "Epica", colorName: "Rosso Monza", power: 90, agility: 70, presence: 88,
            photoPath: CardReview.photoPath(ownerId: "user_1", id: id), spottedArea: "Brera",
            capturedAt: .now.addingTimeInterval(-daysAgo * 86_400))
        r.status = status
        return r
    }

    @Test func ricercaPerMarcaEPopolarità() {
        let ferrari = ManualModelSearch.results(in: index, query: "ferrari")
        #expect(ferrari.map(\.id) == ["ferrari-250-gto", "ferrari-f8"])
        #expect(ManualModelSearch.results(in: index, query: "f8 tributo").map(\.id) == ["ferrari-f8"])
        #expect(ManualModelSearch.results(in: index, query: "  ").isEmpty)
    }

    @Test func annoStimatoSoloConPeriodoCompleto() throws {
        let f8 = try #require(index.model(id: "ferrari-f8"))
        let golf = try #require(index.model(id: "volkswagen-golf"))
        #expect(ManualModelSearch.yearEstimate(f8) == 2021)
        #expect(ManualModelSearch.yearEstimate(golf) == nil)
    }

    @Test func pathFotoComeLaPolicy() {
        let id = UUID(uuidString: "6F9619FF-8B86-D011-B42D-00C04FC964FF")!
        #expect(CardReview.photoPath(ownerId: "user_1", id: id) == "user_1/6f9619ff-8b86-d011-b42d-00c04fc964ff.jpg")
    }

    @Test func inScritturaNienteStato() throws {
        let data = try JSONEncoder().encode(review(.approved))
        let json = try #require(try JSONSerialization.jsonObject(with: data) as? [String: Any])
        #expect(json["status"] == nil)
        #expect(json["owner_id"] as? String == "user_1")
        #expect(json["catalog_model_id"] as? String == "ferrari-f8")
    }

    @Test func statoDalServer() throws {
        struct Reply: Decodable { let status: CardReview.Status }
        let reply = try JSONDecoder().decode(Reply.self, from: Data(#"{"status":"needs_review"}"#.utf8))
        #expect(reply.status == .needsReview)
    }

    @Test func inListaNoApprovateERifiutateVecchie() {
        let list = [review(.pending), review(.needsReview), review(.approved),
                    review(.rejected, daysAgo: 1), review(.rejected, daysAgo: 10)]
        #expect(PendingReviewsSection.visible(list).map(\.status) == [.pending, .needsReview, .rejected])
    }
}
