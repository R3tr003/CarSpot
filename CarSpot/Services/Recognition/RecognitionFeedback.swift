import Foundation
import os

private let feedbackLog = Logger(subsystem: "com.carspot.andrea.app", category: "recognition")

/// Una riga di `public.recognition_feedback` (migration 0014): suggerimenti del motore e scelta
/// dell'utente, più il vettore della foto già anonimizzata. Mai foto, zona o coordinate.
struct RecognitionFeedback: Encodable, Sendable, Equatable {
    enum Outcome: String, Sendable { case top1, top3, manual, none }

    struct Candidate: Encodable, Sendable, Equatable {
        let id: String
        let confidence: Double
    }

    let engine: String
    let engineVersion: String?
    let source: String
    let outcome: String
    let candidates: [Candidate]
    let chosenModelId: String?
    let chosenRank: Int?
    let top1Confidence: Double
    let margin: Double
    let color: String?
    /// Formato testo di pgvector: "[0.01234,-0.5,…]".
    let embedding: String?

    enum CodingKeys: String, CodingKey {
        case engine, source, outcome, candidates, margin, color, embedding
        case engineVersion = "engine_version"
        case chosenModelId = "chosen_model_id"
        case chosenRank = "chosen_rank"
        case top1Confidence = "top1_confidence"
    }

    init(result: RecognitionResult, source: String, outcome: Outcome, chosenModelId: String?) {
        engine = result.engine.rawValue
        engineVersion = result.version
        self.source = source
        self.outcome = outcome.rawValue
        candidates = result.candidates.compactMap { c in
            c.catalogModelId.map { Candidate(id: $0, confidence: Self.clamp(c.confidence)) }
        }
        self.chosenModelId = chosenModelId
        chosenRank = result.rank(ofModelId: chosenModelId)
        top1Confidence = Self.clamp(result.top1Confidence)
        margin = Self.clamp(result.margin)
        color = result.candidates.first?.colorName
        embedding = result.embedding.map(Self.vectorLiteral)
    }

    private static func clamp(_ v: Double) -> Double { min(1, max(0, v)) }

    /// 5 decimali bastano (vettore L2-normalizzato) e tengono la riga sui ~7 KB.
    static func vectorLiteral(_ v: [Float]) -> String {
        "[" + v.map { String(format: "%.5f", $0) }.joined(separator: ",") + "]"
    }

    /// Invio in background, solo con consenso statistiche, utente loggato e motore reale.
    /// Un fallimento si perde: sono dati di misura, non dati dell'utente.
    @MainActor
    func send() {
        guard engine != RecognitionResult.Engine.mock.rawValue,
              AppServices.analytics.consent == .granted,
              SyncService.shared?.userId != nil,
              let backend = SupabaseBackend.shared else { return }
        let store = SupabaseCloudStore(client: backend.client)
        let row = self
        Task.detached {
            do {
                try await store.client.from("recognition_feedback").insert(row, returning: .minimal).execute()
            } catch {
                feedbackLog.error("recognition_feedback non inviato: \(error.localizedDescription)")
                AppServices.errors.record(error, area: .recognition, step: "feedback")
            }
        }
    }
}
