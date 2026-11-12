import Foundation
import Testing
@testable import CarSpot

/// "Modello sbagliato? Segnalalo": limite settimanale, stato della carta, correzione da applicare.
struct CardCorrectionTests {
    private let now = Date(timeIntervalSince1970: 1_800_000_000)
    private let card = UUID()

    private func review(target: UUID?, _ status: CardReview.Status = .pending, daysAgo: Double = 0,
                        model: String = "Panda", id: UUID = UUID()) -> CardReview {
        var r = CardReview(
            id: id, ownerId: "user_1", make: "Fiat", model: model, catalogModelId: nil, year: 2014,
            rarity: "Comune", colorName: nil, power: 30, agility: 80, presence: 20,
            photoPath: CardReview.photoPath(ownerId: "user_1", id: target ?? id), spottedArea: nil,
            capturedAt: now, targetCardId: target)
        r.status = status
        r.createdAt = now.addingTimeInterval(-daysAgo * 86_400)
        r.reviewedAt = r.createdAt
        return r
    }

    @Test func weeklyLimitCountsOnlyCorrectionsOfTheLastSevenDays() {
        let list = [review(target: card, .rejected, daysAgo: 1), review(target: UUID(), .approved, daysAgo: 6),
                    review(target: UUID(), daysAgo: 8),        // fuori finestra
                    review(target: nil, daysAgo: 0)]           // scelta a mano in cattura: non conta
        #expect(CardCorrection.remaining(list, now: now) == 1)
        let full = (0..<4).map { _ in review(target: UUID(), .rejected) }
        #expect(CardCorrection.remaining(full, now: now) == 0)
        #expect(CardCorrection.remaining([], now: now) == CardCorrection.weeklyLimit)
    }

    @Test func stateDistinguishesRecognizedVerifiedAndPending() {
        #expect(CardCorrection.state(of: card, reviews: []) == .recognized)
        #expect(CardCorrection.state(of: card, reviews: [review(target: card, .rejected)]) == .recognized)
        // Nata da una scelta a mano approvata: la verifica ha lo stesso id della carta.
        #expect(CardCorrection.state(of: card, reviews: [review(target: nil, .approved, id: card)]) == .verified)
        #expect(CardCorrection.state(of: card, reviews: [review(target: card, .approved)]) == .verified)
        #expect(CardCorrection.state(of: card, reviews: [review(target: card, .approved),
                                                         review(target: card, .needsReview)]) == .correctionPending)
        // Le verifiche di altre carte non contano.
        #expect(CardCorrection.state(of: card, reviews: [review(target: UUID(), .approved)]) == .recognized)
    }

    @Test func onlyTheLatestApprovedCorrectionIsApplied() {
        let older = review(target: card, .approved, daysAgo: 3, model: "Punto")
        let newer = review(target: card, .approved, daysAgo: 1, model: "Panda")
        let pending = review(target: card, .pending, daysAgo: 0, model: "Tipo")
        let latest = CardCorrection.latestApproved([newer, pending, older])
        #expect(latest[card]?.model == "Panda")
        #expect(latest.count == 1)
    }

    @Test func correctionUsesTheCardPhotoAndSendsTheTarget() throws {
        let r = review(target: card)
        #expect(r.photoPath == CardReview.photoPath(ownerId: "user_1", id: card))
        let json = try #require(try JSONSerialization.jsonObject(with: JSONEncoder().encode(r)) as? [String: Any])
        #expect(json["target_card_id"] as? String == card.uuidString)
        #expect(json["status"] == nil)
    }
}
