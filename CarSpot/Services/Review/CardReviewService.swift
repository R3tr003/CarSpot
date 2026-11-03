import Foundation
import Supabase

/// Carta scelta a mano ("Nessuna di queste") in attesa di verifica (`public.card_reviews`).
/// Contiene già la carta calcolata: all'approvazione il server la crea con lo stesso `id` e
/// l'app la riceve col pull normale. Finché non è approvata il giocatore non riceve nulla.
struct CardReview: Codable, Sendable, Identifiable, Equatable {
    enum Status: String, Codable, Sendable {
        case pending, approved, rejected
        case needsReview = "needs_review"
    }

    let id: UUID
    let ownerId: String
    let make: String
    let model: String
    let catalogModelId: String?
    let year: Int?
    let rarity: String
    let colorName: String?
    let power: Int
    let agility: Int
    let presence: Int
    let photoPath: String
    let spottedArea: String?
    let capturedAt: Date
    /// Deciso dal server (Gemini o revisione a mano): solo in lettura.
    var status: Status = .pending
    /// Solo in lettura, per le statistiche: chi ha deciso ("ai" | "human") e quando.
    var resolvedBy: String?
    var reviewedAt: Date?
    var createdAt: Date?

    var title: String { "\(make) \(model)" }

    /// Path nel bucket `spots`, lo stesso che la policy della 0013 pretende.
    static func photoPath(ownerId: String, id: UUID) -> String {
        "\(ownerId)/\(id.uuidString.lowercased()).jpg"
    }

    enum CodingKeys: String, CodingKey {
        case id, make, model, year, rarity, power, agility, presence, status
        case ownerId = "owner_id"
        case catalogModelId = "catalog_model_id"
        case colorName = "color_name"
        case photoPath = "photo_path"
        case spottedArea = "spotted_area"
        case capturedAt = "captured_at"
        case resolvedBy = "resolved_by"
        case reviewedAt = "reviewed_at"
        case createdAt = "created_at"
    }

    /// In scrittura solo le colonne concesse al client (niente `status`).
    func encode(to encoder: any Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(id, forKey: .id)
        try c.encode(ownerId, forKey: .ownerId)
        try c.encode(make, forKey: .make)
        try c.encode(model, forKey: .model)
        try c.encodeIfPresent(catalogModelId, forKey: .catalogModelId)
        try c.encodeIfPresent(year, forKey: .year)
        try c.encode(rarity, forKey: .rarity)
        try c.encodeIfPresent(colorName, forKey: .colorName)
        try c.encode(power, forKey: .power)
        try c.encode(agility, forKey: .agility)
        try c.encode(presence, forKey: .presence)
        try c.encode(photoPath, forKey: .photoPath)
        try c.encodeIfPresent(spottedArea, forKey: .spottedArea)
        try c.encode(capturedAt, forKey: .capturedAt)
    }
}

enum CardReviewError: LocalizedError, Equatable {
    /// Ospite o backend non configurato: la verifica passa dal server.
    case signInRequired

    var errorDescription: String? {
        String(localized: "Accedi per inviare la foto in verifica.")
    }
}

/// Invio e stato delle verifiche (convenzione: dietro protocollo, remoto o locale da `AppConfig`).
protocol CardReviewService: Sendable {
    /// Carica la foto, registra la richiesta e chiede la verifica. Restituisce lo stato deciso
    /// (o `.pending` se la verifica non è partita: si riprova con `verify`).
    func submit(_ review: CardReview, photo: Data) async throws -> CardReview.Status
    /// Chiede (di nuovo) la verifica di una richiesta `pending`; idempotente lato server.
    func verify(id: UUID) async throws -> CardReview.Status
    /// Le richieste dell'utente, dalla più recente.
    func fetchMine() async throws -> [CardReview]
}

/// Senza backend (ospite, chiavi assenti): niente verifica, quindi niente invio.
struct LocalCardReviewService: CardReviewService {
    func submit(_ review: CardReview, photo: Data) async throws -> CardReview.Status {
        throw CardReviewError.signInRequired
    }
    func verify(id: UUID) async throws -> CardReview.Status { throw CardReviewError.signInRequired }
    func fetchMine() async throws -> [CardReview] { [] }
}

/// Supabase: foto nel bucket `spots`, riga in `card_reviews`, verifica dalla Edge Function
/// `verify-card` (Gemini; i casi dubbi vanno in revisione a mano).
struct SupabaseCardReviewService: CardReviewService {
    let store: SupabaseCloudStore

    func submit(_ review: CardReview, photo: Data) async throws -> CardReview.Status {
        let errors = AppServices.errors
        errors.metric(distribution: "review.photo_kb", value: Double(photo.count) / 1024)
        try await errors.measure("review.upload", operation: "review") {
            try await store.uploadPhoto(photo, path: review.photoPath)
        }
        do {
            try await store.client.from("card_reviews").insert(review, returning: .minimal).execute()
        } catch let error as PostgrestError where error.code == "23505" {
            // Già registrata da un tentativo precedente.
        }
        // La richiesta è salvata: se la verifica non parte ora resta `pending` e si riprova.
        return (try? await verify(id: review.id)) ?? .pending
    }

    func verify(id: UUID) async throws -> CardReview.Status {
        guard let token = try await Self.sessionToken() else { throw RecognitionError.unauthorized }
        var request = URLRequest(url: AppConfig.supabaseURL.appendingPathComponent("functions/v1/verify-card"))
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        request.setValue(AppConfig.supabaseKey, forHTTPHeaderField: "apikey")
        request.httpBody = try JSONEncoder().encode(["reviewId": id.uuidString.lowercased()])

        let (data, response) = try await AppServices.errors.measure("review.verify", operation: "review") {
            try await URLSession.shared.data(for: request)
        }
        let code = (response as? HTTPURLResponse)?.statusCode ?? -1
        AppServices.errors.metric(count: "review.verify_status", attributes: ["code": .int(code)])
        switch code {
        case 200..<300: break
        case 401: throw RecognitionError.unauthorized
        case 429: throw RecognitionError.rateLimited
        case let code: throw RecognitionError.network("status \(code)")
        }
        struct Reply: Decodable { let status: CardReview.Status }
        return try JSONDecoder().decode(Reply.self, from: data).status
    }

    func fetchMine() async throws -> [CardReview] {
        try await store.client.from("card_reviews")
            .select("id,owner_id,make,model,catalog_model_id,year,rarity,color_name,power,agility,presence,photo_path,spotted_area,captured_at,status,resolved_by,reviewed_at,created_at")
            .order("created_at", ascending: false)
            .limit(50)
            .execute()
            .value
    }

    /// Token Clerk dal main actor (l'esistenziale `AuthService` non è Sendable).
    @MainActor
    private static func sessionToken() async throws -> String? {
        try await AppServices.auth.sessionToken()
    }
}
