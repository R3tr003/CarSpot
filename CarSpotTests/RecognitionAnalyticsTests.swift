import Testing
import Foundation
@testable import CarSpot

/// Metadati del riconoscimento per metriche e `recognition_feedback`.
struct RecognitionAnalyticsTests {

    private func candidate(_ model: String, _ confidence: Double, id: String?) -> VehicleCandidate {
        VehicleCandidate(make: "Audi", model: model, yearEstimate: nil, confidence: confidence,
                         colorName: "Rosso", catalogModelId: id)
    }

    private var result: RecognitionResult {
        RecognitionResult(
            candidates: [candidate("A5", 0.7, id: "audi-a5"), candidate("A4", 0.2, id: "audi-a4"),
                         candidate("TT", 0.05, id: "audi-tt")],
            engine: .onDevice, version: "siglip2b-pal8/cat1",
            ranking: ["audi-a5", "audi-a4", "audi-tt", "audi-a3"],
            familyRank: ["audi-a5": 1, "audi-a5-8t": 1, "audi-a4": 2, "audi-tt": 3, "audi-a3": 4],
            embedding: [0.6, 0.8])
    }

    @Test func distaccoEPosizione() {
        #expect(abs(result.margin - 0.5) < 1e-9)
        #expect(result.rank(ofModelId: "audi-a5-8t") == 1)   // stessa famiglia dell'A5
        #expect(result.rank(ofModelId: "audi-a3") == 4)
        #expect(result.rank(ofModelId: "fiat-panda") == nil)
        #expect(result.rank(ofModelId: nil) == nil)
    }

    @Test func rigaDiFeedback() throws {
        let row = RecognitionFeedback(result: result, source: "camera", outcome: .manual, chosenModelId: "audi-a3")
        #expect(row.chosenRank == 4)
        #expect(row.candidates.map(\.id) == ["audi-a5", "audi-a4", "audi-tt"])
        #expect(row.embedding == "[0.60000,0.80000]")
        #expect(row.color == "Rosso")

        let json = try #require(try JSONSerialization.jsonObject(with: JSONEncoder().encode(row)) as? [String: Any])
        // Solo le colonne concesse dalla 0014: niente owner, zona o foto.
        #expect(Set(json.keys) == ["engine", "engine_version", "source", "outcome", "candidates",
                                    "chosen_model_id", "chosen_rank", "top1_confidence", "margin",
                                    "color", "embedding"])
        #expect(json["outcome"] as? String == "manual")
    }

    @Test func confidenzeFuoriScalaRestanoInZeroUno() {
        let r = RecognitionResult(candidates: [candidate("A5", 1.4, id: "audi-a5")], engine: .onDevice)
        let row = RecognitionFeedback(result: r, source: "library", outcome: .top1, chosenModelId: "audi-a5")
        #expect(row.top1Confidence == 1)
        #expect(row.margin == 1)
        #expect(row.embedding == nil)
        #expect(CaptureViewModel.percent(1.4) == 100)
        #expect(CaptureViewModel.percent(-0.2) == 0)
    }

    @Test func classificaPerFamiglia() throws {
        let labels = """
        {"dim":2,"logitScale":10,"popularityWeight":0,"models":[
         {"id":"audi-a5","make":"Audi","model":"A5","family":0,"popularity":1,"yearStart":null,"yearEnd":null},
         {"id":"audi-a5-8t","make":"Audi","model":"A5 8T","family":0,"popularity":1,"yearStart":null,"yearEnd":null},
         {"id":"fiat-panda","make":"Fiat","model":"Panda","family":2,"popularity":1,"yearStart":null,"yearEnd":null}]}
        """
        let rows: [Float16] = [1, 0, 1, 0, 0, 1]
        let ranker = try CarRanker(labels: Data(labels.utf8), vectors: rows.withUnsafeBufferPointer { Data(buffer: $0) })
        #expect(ranker.familyRanks(of: ["fiat-panda", "audi-a5"]) == ["fiat-panda": 1, "audi-a5": 2, "audi-a5-8t": 2])
        #expect(ranker.version.hasSuffix("/cat0"))
    }

    @Test @MainActor func contatoriDelProfilo() {
        RecognitionStats.reset()
        defer { RecognitionStats.reset() }
        RecognitionStats.record(.top3)
        RecognitionStats.record(.top1)
        RecognitionStats.record(.top1)
        RecognitionStats.record(.manual)
        let id = UUID()
        #expect(RecognitionStats.recordResolution(id: id, approved: true))
        #expect(!RecognitionStats.recordResolution(id: id, approved: true))   // contata una volta sola

        let s = RecognitionStats.snapshot
        #expect(s.captures == 4)
        #expect(s.top1AcceptRate == 50)
        #expect(s.manual == 1)
        #expect(s.reviewsApproved == 1)
        #expect(s.firstResult == "top3")
    }

    /// GA4 lascia `(not set)` le dimensioni che arrivano come numeri: vanno inviate come testo.
    @Test @MainActor func dimensioniNumericheInviateComeTestoAGoogleAnalytics() {
        let selected = GoogleAnalyticsService.parameters(for: .candidateSelected(
            rank: 2, wasPreselected: true, changedSelection: false,
            chosenConfidence: 40, top1Confidence: 70, sameMakeAsTop1: true))
        #expect(selected["rank"] as? String == "2")
        #expect(selected["top1_confidence"] as? String == "70")
        #expect(selected["chosen_confidence"] as? Int == 40)   // metrica: resta numero
        #expect(selected["was_preselected"] as? String == "true")
        #expect(GoogleAnalyticsService.parameters(for: .levelUp(level: 6))["level"] as? String == "6")
        #expect(GoogleAnalyticsService.parameters(for: .onboardingStepViewed(step: 3))["step"] as? String == "3")
    }
}
