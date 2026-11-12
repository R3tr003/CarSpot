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
    /// Carta già nel Garage da correggere ("Modello sbagliato?"); nil = scelta a mano in cattura.
    var targetCardId: UUID? = nil
    /// Deciso dal server (Gemini o revisione a mano): solo in lettura.
    var status: Status = .pending
    /// Solo in lettura, per le statistiche: chi ha deciso ("ai" | "human") e quando.
    var resolvedBy: String?
    var reviewedAt: Date?
    var createdAt: Date?

    var title: String { "\(make) \(model)" }

    /// Path nel bucket `spots`, lo stesso che la policy pretende (0013; per le correzioni, 0019,
    /// è la foto della carta: passa il suo id).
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
        case targetCardId = "target_card_id"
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
        try c.encodeIfPresent(targetCardId, forKey: .targetCardId)
    }
}

enum CardReviewError: LocalizedError, Equatable {
    /// Ospite o backend non configurato: la verifica passa dal server.
    case signInRequired
    /// Il server ha rifiutato la segnalazione (limite settimanale, già in verifica…, 0019).
    case correctionRefused

    var errorDescription: String? {
        switch self {
        case .signInRequired: String(localized: "Accedi per inviare la foto in verifica.")
        case .correctionRefused: String(localized: "Segnalazione non accettata: limite settimanale, una già in verifica o la stessa auto già nel Garage.")
        }
    }
}

/// Invio e stato delle verifiche (convenzione: dietro protocollo, remoto o locale da `AppConfig`).
protocol CardReviewService: Sendable {
    /// Carica la foto e registra la richiesta `pending`: da qui in poi non si perde. Il verdetto
    /// lo chiede `verify`, a parte, così l'interfaccia non resta ferma ad aspettarlo.
    func submit(_ review: CardReview, photo: Data) async throws
    /// Chiede la verifica di una richiesta `pending`; idempotente lato server.
    func verify(id: UUID) async throws -> CardReview.Status
    /// Le richieste dell'utente, dalla più recente.
    func fetchMine() async throws -> [CardReview]
    /// Segnala il modello giusto di una carta del Garage: la foto è già nel cloud, si registra
    /// solo la richiesta. Il server controlla limite e regole (0019).
    func submitCorrection(_ review: CardReview) async throws
    /// Segnalazioni dell'utente (con `targetCardId`), dalla più recente.
    func fetchCorrections() async throws -> [CardReview]
    /// Verifiche che riguardano la carta: quella che l'ha creata e le sue correzioni.
    func fetchReviews(forCard id: UUID) async throws -> [CardReview]
}

/// Senza backend (ospite, chiavi assenti): niente verifica, quindi niente invio.
struct LocalCardReviewService: CardReviewService {
    func submit(_ review: CardReview, photo: Data) async throws {
        throw CardReviewError.signInRequired
    }
    func verify(id: UUID) async throws -> CardReview.Status { throw CardReviewError.signInRequired }
    func fetchMine() async throws -> [CardReview] { [] }
    func submitCorrection(_ review: CardReview) async throws { throw CardReviewError.signInRequired }
    func fetchCorrections() async throws -> [CardReview] { [] }
    func fetchReviews(forCard id: UUID) async throws -> [CardReview] { [] }
}

/// Supabase: foto nel bucket `spots`, riga in `card_reviews`, verifica dalla Edge Function
/// `verify-card` (Gemini; i casi dubbi vanno in revisione a mano).
struct SupabaseCardReviewService: CardReviewService {
    let store: SupabaseCloudStore

    func submit(_ review: CardReview, photo: Data) async throws {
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

    private static let columns = "id,owner_id,make,model,catalog_model_id,year,rarity,color_name,power,agility,presence,photo_path,spotted_area,captured_at,target_card_id,status,resolved_by,reviewed_at,created_at"

    /// Solo le scelte a mano in cattura: le correzioni hanno il loro elenco (`fetchCorrections`).
    func fetchMine() async throws -> [CardReview] {
        try await store.client.from("card_reviews")
            .select(Self.columns)
            .is("target_card_id", value: nil)
            .order("created_at", ascending: false)
            .limit(50)
            .execute()
            .value
    }

    func submitCorrection(_ review: CardReview) async throws {
        do {
            try await store.client.from("card_reviews").insert(review, returning: .minimal).execute()
        } catch let error as PostgrestError where error.code == "23505" {
            // Già registrata da un tentativo precedente.
        } catch let error as PostgrestError where error.code == "P0001" {
            throw CardReviewError.correctionRefused
        }
    }

    func fetchCorrections() async throws -> [CardReview] {
        try await store.client.from("card_reviews")
            .select(Self.columns)
            .not("target_card_id", operator: .is, value: "null")
            .order("created_at", ascending: false)
            .limit(100)
            .execute()
            .value
    }

    func fetchReviews(forCard id: UUID) async throws -> [CardReview] {
        let key = id.uuidString.lowercased()
        return try await store.client.from("card_reviews")
            .select(Self.columns)
            .or("id.eq.\(key),target_card_id.eq.\(key)")
            .order("created_at", ascending: false)
            .execute()
            .value
    }

    /// Token Clerk dal main actor (l'esistenziale `AuthService` non è Sendable).
    @MainActor
    private static func sessionToken() async throws -> String? {
        try await AppServices.auth.sessionToken()
    }
}
