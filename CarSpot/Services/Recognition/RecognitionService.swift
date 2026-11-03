import Foundation

/// A candidate match returned by the recognition pipeline. The year is an
/// estimate by design (real-world accuracy ~75–85% ±2y), hence optional/soft.
struct VehicleCandidate: Identifiable, Hashable, Sendable, Codable {
    var id = UUID()
    var make: String
    var model: String
    var yearEstimate: Int?
    /// 0...1 model confidence.
    var confidence: Double
    /// Colore riconosciuto dalla foto (chiave italiana del catalogo stringhe); nil = non noto.
    var colorName: String? = nil
    /// Id del modello nel catalogo (motore on-device); nil per mock e remoto.
    var catalogModelId: String? = nil

    var title: String { "\(make) \(model)" }
    var confidencePercent: Int { Int((confidence * 100).rounded()) }

    private enum CodingKeys: String, CodingKey { case make, model, yearEstimate, confidence }
}

/// Esito completo di un riconoscimento: i candidati per la UI più quello che serve alle metriche.
struct RecognitionResult: Sendable {
    /// Motore che ha risposto: valori stabili per le statistiche.
    enum Engine: String, Sendable { case onDevice = "on_device", mock, remote }

    var candidates: [VehicleCandidate]
    var engine: Engine
    /// Versione di encoder + vettori del catalogo, per confrontare la precisione fra versioni.
    var version: String?
    /// Id catalogo dei modelli in ordine (uno per famiglia), fino a 50.
    var ranking: [String] = []
    /// Posizione (1…50) della famiglia di OGNI modello delle famiglie in classifica: "A5" e
    /// "A5 8T" hanno lo stesso posto. Serve a sapere dov'era l'auto cercata a mano.
    var familyRank: [String: Int] = [:]
    /// Vettore della foto (già anonimizzata), L2-normalizzato: solo per `recognition_feedback`.
    var embedding: [Float]?
    /// Tempi in ms dei passi on-device (`load` solo alla prima foto).
    var timings: [String: Double] = [:]
    /// Probabilità che nella foto ci sia un'auto (controllo prima dei candidati); nil se non misurata.
    var carProbability: Double?

    var top1Confidence: Double { candidates.first?.confidence ?? 0 }
    /// Distacco fra primo e secondo: quanto il motore era deciso.
    var margin: Double {
        guard let first = candidates.first else { return 0 }
        return max(0, first.confidence - (candidates.dropFirst().first?.confidence ?? 0))
    }

    /// Posizione (1…50) del modello nella classifica del motore; nil se non c'è.
    func rank(ofModelId id: String?) -> Int? {
        guard let id else { return nil }
        return familyRank[id] ?? ranking.firstIndex(of: id).map { $0 + 1 }
    }
}

enum RecognitionError: LocalizedError {
    case noMatch
    /// Encoder o vettori del catalogo mancanti o non coerenti (problema dell'app, non della foto).
    case modelUnavailable
    case network(String)
    /// Nessuna sessione valida (token assente o rifiutato, HTTP 401).
    case unauthorized
    /// Limite giornaliero di riconoscimenti raggiunto (HTTP 429).
    case rateLimited

    var errorDescription: String? {
        switch self {
        case .noMatch: return String(localized: "Nessuna auto riconosciuta. Prova un'inquadratura frontale 3/4.")
        case .modelUnavailable: return String(localized: "Non sono riuscito a riconoscere l'auto. Riprova.")
        case .network(let m): return String(localized: "Errore di rete: \(m)")
        case .unauthorized: return String(localized: "Sessione scaduta. Accedi di nuovo per riconoscere le auto.")
        case .rateLimited: return String(localized: "Hai raggiunto il limite di riconoscimenti di oggi. Riprova domani.")
        }
    }
}

/// Turns an (already anonymized) JPEG into ranked candidate matches.
/// `Data` rather than `UIImage` so it crosses actor boundaries safely.
protocol RecognitionService: Sendable {
    func recognize(imageData: Data) async throws -> RecognitionResult
}
