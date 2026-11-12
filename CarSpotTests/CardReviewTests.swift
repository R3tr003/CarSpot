import Testing
import Foundation
import Supabase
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

    /// La forma reale di una riga (date con i microsecondi): se non si decodifica, la sezione resta vuota.
    @Test func rigaDelServerSiDecodifica() throws {
        let json = #"""
        [{"id":"e4401132-946b-48c1-815b-b4e79e4cfedf","owner_id":"user_1","make":"Ferrari","model":"SF90 Stradale",
          "catalog_model_id":"ferrari-sf90-stradale","year":2020,"rarity":"Leggendaria","color_name":null,
          "power":99,"agility":90,"presence":95,"photo_path":"user_1/e4401132-946b-48c1-815b-b4e79e4cfedf.jpg",
          "spotted_area":"Niguarda","captured_at":"2026-11-06T10:47:43.322+00:00","status":"rejected",
          "resolved_by":"ai","reviewed_at":"2026-11-06T10:47:48.623737+00:00",
          "created_at":"2026-11-06T10:47:44.268989+00:00"}]
        """#
        let rows = try PostgrestClient.Configuration.jsonDecoder.decode([CardReview].self, from: Data(json.utf8))
        let row = try #require(rows.first)
        #expect(row.status == .rejected)
        #expect(row.resolvedBy == "ai")
        #expect(row.reviewedAt != nil)
        #expect(PendingReviewsSection.visible(rows, now: row.capturedAt).count == 1)
    }

    @Test func inListaNoApprovateERifiutateVecchie() {
        let list = [review(.pending), review(.needsReview), review(.approved),
                    review(.rejected, daysAgo: 1), review(.rejected, daysAgo: 10)]
        #expect(PendingReviewsSection.visible(list).map(\.status) == [.pending, .needsReview, .rejected])
    }
}
