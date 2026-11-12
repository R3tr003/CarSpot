import Foundation
import AuthenticationServices
import ClerkKit
import os

/// Auth reale via Clerk. Solo con `AppConfig.isClerkConfigured` (Clerk va configurato in
/// `CarSpotApp.init`: toccare `Clerk.shared` prima assert in debug).
/// `state` legge `Clerk.shared.user` (osservabile): le view si aggiornano da sole.
@MainActor
@Observable
final class ClerkAuthService: AuthService {
    /// Chiave dell'ex modalità ospite persistita: oggi viene solo rimossa all'avvio.
    private static let legacyGuestKey = "clerkGuestMode"
    private static let log = Logger(subsystem: "com.carspot.andrea.app", category: "auth")

    /// Ospite solo in memoria (debug `-skipAuth`). Stored property per essere osservata.
    private var isGuest = false

    /// Tentativo di accesso/registrazione col codice in corso (serve a verify/resend).
    private enum CodeAttempt {
        case signIn(SignIn, CodeChannel)
        case signUp(SignUp, CodeChannel)
    }
    @ObservationIgnored private var codeAttempt: CodeAttempt?
    /// Esito dell'ultimo accesso: registrazione (true) o accesso a un account esistente.
    @ObservationIgnored private(set) var lastSignInIsNewUser: Bool?

    init() {
        UserDefaults.standard.removeObject(forKey: Self.legacyGuestKey)
    }

    var state: AuthState {
        if let user = Clerk.shared.user { return .signedIn(userId: user.id) }
        return isGuest ? .guest : .signedOut
    }

    /// Pronto con ambiente e client caricati, oppure subito se il portachiavi ha già una
    /// sessione: si entra da loggati e Clerk la verifica in background (se il server la
    /// rifiuta, `user` diventa nil e `RootGate` torna al login).
    var isReady: Bool { Clerk.shared.isLoaded || Clerk.shared.user != nil }

    func signInWithApple() async throws {
        try await perform(method: "apple") { try await Clerk.shared.auth.signInWithApple() }
    }

    func signInWithGoogle() async throws {
        try await perform(method: "google") { try await Clerk.shared.auth.signInWithOAuth(provider: .google) }
    }

    func startCodeSignIn(_ channel: CodeChannel, identifier: String) async throws {
        try await AppServices.errors.measure("auth.code.send", operation: "auth") {
            try await sendCode(channel, identifier: identifier)
        }
    }

    private func sendCode(_ channel: CodeChannel, identifier: String) async throws {
        let id = identifier.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !id.isEmpty else { throw AuthCodeError.invalidIdentifier }
        do {
            // Prima accesso (invia già il codice); se l'account non esiste → registrazione.
            let signIn = switch channel {
            case .email: try await Clerk.shared.auth.signInWithEmailCode(emailAddress: id)
            case .phone: try await Clerk.shared.auth.signInWithPhoneCode(phoneNumber: id)
            }
            codeAttempt = .signIn(signIn, channel)
        } catch let e as ClerkAPIError where Self.notFoundCodes.contains(e.code) {
            do {
                // Il consenso è la frase sotto i pulsanti di `LoginView`, da cui parte ogni accesso.
                var signUp = switch channel {
                case .email: try await Clerk.shared.auth.signUp(emailAddress: id, legalAccepted: true)
                case .phone: try await Clerk.shared.auth.signUp(phoneNumber: id, legalAccepted: true)
                }
                signUp = switch channel {
                case .email: try await signUp.sendEmailCode()
                case .phone: try await signUp.sendPhoneCode()
                }
                codeAttempt = .signUp(signUp, channel)
            } catch {
                throw fail("Registrazione col codice fallita", error)
            }
        } catch {
            throw fail("Invio codice fallito", error)
        }
    }

    func verifyCode(_ code: String) async throws {
        try await AppServices.errors.measure("auth.code.verify", operation: "auth") {
            try await checkCode(code)
        }
    }

    private func checkCode(_ code: String) async throws {
        guard let attempt = codeAttempt else { throw AuthCodeError.expired }
        let channel: CodeChannel = switch attempt {
        case .signIn(_, let channel), .signUp(_, let channel): channel
        }
        do {
            switch attempt {
            case .signIn(let signIn, _):
                let result = try await signIn.verifyCode(code)
                guard result.status == .complete, let sessionId = result.createdSessionId else {
                    if result.firstFactorVerification?.status == .expired { throw AuthCodeError.expired }
                    Self.log.error("Accesso non completato, stato: \(result.status.rawValue, privacy: .public)")
                    throw AuthCodeError.generic(Self.debugSuffix(String(localized: "Accesso non completato. Riprova."),
                                                                 "stato \(result.status.rawValue)"))
                }
                try await activate(sessionId: sessionId)
            case .signUp(let signUp, let channel):
                let result = switch channel {
                case .email: try await signUp.verifyEmailCode(code)
                case .phone: try await signUp.verifyPhoneCode(code)
                }
                guard result.status == .complete, let sessionId = result.createdSessionId else {
                    let key = channel == .email ? "email_address" : "phone_number"
                    if result.verifications[key]??.status == .expired { throw AuthCodeError.expired }
                    let missing = result.missingFields.map(\.rawValue).joined(separator: ",")
                    Self.log.error("Registrazione incompleta: stato \(String(describing: result.status), privacy: .public), campi mancanti [\(missing, privacy: .public)]")
                    throw AuthCodeError.generic(Self.debugSuffix(
                        String(localized: "Registrazione non completata: servono altri dati. Prova con Google o Apple."),
                        "stato \(String(describing: result.status)), mancano [\(missing)]"))
                }
                try await activate(sessionId: sessionId)
            }
            if case .signUp = attempt { lastSignInIsNewUser = true } else { lastSignInIsNewUser = false }
            codeAttempt = nil
            setGuest(false)
            Self.trackSignIn(method: channel.analyticsMethod, success: true)
        } catch {
            Self.trackSignIn(method: channel.analyticsMethod, success: false, error: error)
            throw fail("Verifica codice fallita", error)
        }
    }

    func resendCode() async throws {
        guard let attempt = codeAttempt else { throw AuthCodeError.expired }
        do {
            switch attempt {
            case .signIn(let signIn, let channel):
                let updated = switch channel {
                case .email: try await signIn.sendEmailCode()
                case .phone: try await signIn.sendPhoneCode()
                }
                codeAttempt = .signIn(updated, channel)
            case .signUp(let signUp, let channel):
                let updated = switch channel {
                case .email: try await signUp.sendEmailCode()
                case .phone: try await signUp.sendPhoneCode()
                }
                codeAttempt = .signUp(updated, channel)
            }
        } catch {
            throw fail("Reinvio codice fallito", error)
        }
    }

    func continueAsGuest() {
        setGuest(true)
    }

    func signOut() async throws {
        if Clerk.shared.user != nil {
            try await Clerk.shared.auth.signOut()
        }
        setGuest(false)
    }

    func deleteAccount() async throws {
        guard let user = Clerk.shared.user else { throw AppError.generic }
        do {
            try await user.delete()
        } catch {
            Self.log.error("Eliminazione account fallita: \(Self.describe(error), privacy: .private)")
            AppServices.errors.record(error, area: .auth, step: "delete_account")
            throw error
        }
        // Normalmente Clerk azzera già la sessione; se resta un utente locale, la chiude.
        if Clerk.shared.user != nil {
            try? await Clerk.shared.auth.signOut()
        }
        setGuest(false)
    }

    func sessionToken() async throws -> String? {
        try await Clerk.shared.auth.getToken()
    }

    var personName: PersonName? {
        PersonName(first: Clerk.shared.user?.firstName, last: Clerk.shared.user?.lastName)
    }

    var accountImageURL: URL? {
        guard let user = Clerk.shared.user else { return nil }
        if user.hasImage, !user.imageUrl.isEmpty, let url = URL(string: user.imageUrl) { return url }
        return user.externalAccounts
            .compactMap(\.imageUrl)
            .first { !$0.isEmpty }
            .flatMap { URL(string: $0) }
    }

    func updatePersonName(first: String, last: String) async throws {
        guard let user = Clerk.shared.user else { throw AppError.signInFailed }
        do {
            try await user.update(.init(
                firstName: first.trimmingCharacters(in: .whitespacesAndNewlines),
                lastName: last.trimmingCharacters(in: .whitespacesAndNewlines)
            ))
        } catch {
            Self.log.error("Salvataggio nome fallito: \(Self.describe(error), privacy: .private)")
            AppServices.errors.record(error, area: .auth, step: "update_name")
            throw error
        }
    }

    // MARK: - Privato

    /// Esegue il flusso di login; l'annullamento dell'utente esce in silenzio.
    private func perform(method: String, _ flow: () async throws -> TransferFlowResult) async throws {
        do {
            let result = try await flow()
            try await finish(result)
            if case .signUp = result { lastSignInIsNewUser = true } else { lastSignInIsNewUser = false }
            setGuest(false)
            Self.trackSignIn(method: method, success: true)
        } catch where Self.isCancellation(error) {
            Self.log.debug("Login annullato dall'utente")
        } catch {
            Self.trackSignIn(method: method, success: false, error: error)
            Self.log.error("Login fallito: \(error.localizedDescription, privacy: .public)")
            AppServices.errors.record(error, area: .auth, step: "oauth")
            throw error
        }
    }

    /// Chiude il flusso OAuth: il ritorno di Clerk non implica una sessione. Una registrazione
    /// nuova resta in attesa del consenso legale, che l'SDK non può passare da solo.
    private func finish(_ result: TransferFlowResult) async throws {
        switch result {
        case .signIn(let signIn):
            guard signIn.status == .complete, let sessionId = signIn.createdSessionId else {
                throw Self.incomplete("accesso, stato \(signIn.status.rawValue)")
            }
            try await activate(sessionId: sessionId)
        case .signUp(let pending):
            // Il consenso è la frase sotto i pulsanti di `LoginView`, da cui parte ogni accesso.
            let signUp = pending.missingFields.contains(.legalAccepted)
                ? try await pending.update(legalAccepted: true)
                : pending
            guard signUp.status == .complete, let sessionId = signUp.createdSessionId else {
                let missing = signUp.missingFields.map(\.rawValue).joined(separator: ",")
                throw Self.incomplete("registrazione, stato \(String(describing: signUp.status)), mancano [\(missing)]")
            }
            try await activate(sessionId: sessionId)
        }
    }

    private static func incomplete(_ detail: String) -> AuthCodeError {
        log.error("OAuth non completato: \(detail, privacy: .public)")
        return .generic(debugSuffix(String(localized: "Accesso non completato. Riprova."), detail))
    }

    /// Metrica + log operativo dell'esito. `method` è un valore enumerato (google | apple |
    /// email | phone); gli annullamenti dell'utente non contano come fallimenti.
    private static func trackSignIn(method: String, success: Bool, error: (any Error)? = nil) {
        if let error, isCancellation(error) { return }
        let result = success ? "success" : "failure"
        let attributes: TelemetryAttributes = ["method": .string(method), "result": .string(result)]
        AppServices.errors.metric(count: "auth.sign_in", attributes: attributes)
        AppServices.errors.log("sign in finished", level: success ? .info : .warning, attributes: attributes)
    }

    /// Codici Clerk per "account inesistente" → si passa alla registrazione.
    private static let notFoundCodes: Set<String> = ["form_identifier_not_found", "invitation_account_not_exists"]

    /// Attiva la sessione creata dal codice, se Clerk non l'ha già resa corrente.
    private func activate(sessionId: String) async throws {
        guard Clerk.shared.session?.id != sessionId else { return }
        do {
            try await Clerk.shared.auth.setActive(sessionId: sessionId)
        } catch {
            // Passo separato per capire dalla diagnostica se fallisce l'attivazione.
            throw fail("Attivazione sessione fallita", error)
        }
    }

    /// Logga e converte l'errore in `AuthCodeError`. In debug l'errore generico porta
    /// anche passo e causa reale (codice Clerk), per diagnosticare dal telefono.
    private func fail(_ what: StaticString, _ error: any Error) -> any Error {
        let mapped = Self.map(error)
        Self.log.error("\(what, privacy: .public): \(Self.describe(error), privacy: .private)")
        // Al report remoto solo gli errori inattesi (codice sbagliato/scaduto sono normali).
        if case .generic? = mapped as? AuthCodeError {
            AppServices.errors.record(error, area: .auth, step: what)
        }
        #if DEBUG
        if !(error is AuthCodeError), case .generic(let message)? = mapped as? AuthCodeError {
            return AuthCodeError.generic("\(message)\n[debug] \(what): \(Self.describe(error))")
        }
        #endif
        return mapped
    }

    /// Dettaglio aggiunto al messaggio solo nelle build di debug.
    private static func debugSuffix(_ message: String, _ detail: String) -> String {
        #if DEBUG
        "\(message)\n[debug] \(detail)"
        #else
        message
        #endif
    }

    private static func describe(_ error: any Error) -> String {
        if let e = error as? ClerkAPIError {
            return "\(e.code) — \(e.longMessage ?? e.message ?? "")"
        }
        return "\(type(of: error)) — \(error.localizedDescription)"
    }

    private static func map(_ error: any Error) -> any Error {
        if error is AuthCodeError || isCancellation(error) { return error }
        if let e = error as? ClerkAPIError {
            switch e.code {
            case "form_code_incorrect":
                return AuthCodeError.wrongCode
            case "verification_expired", "form_code_expired":
                return AuthCodeError.expired
            case "form_param_format_invalid", "form_identifier_invalid", "form_param_nil",
                 "form_param_value_invalid":
                return AuthCodeError.invalidIdentifier
            case "too_many_requests", "rate_limit_exceeded":
                return AuthCodeError.tooManyAttempts
            case "unsupported_country_code":
                return AuthCodeError.unsupportedCountry
            default:
                return AuthCodeError.generic(AppError.generic.message)
            }
        }
        return AuthCodeError.generic(AppError.generic.message)
    }

    private func setGuest(_ value: Bool) {
        isGuest = value
    }

    private static func isCancellation(_ error: any Error) -> Bool {
        if error is CancellationError { return true }
        if let e = error as? ASAuthorizationError, e.code == .canceled { return true }
        if let e = error as? ASWebAuthenticationSessionError, e.code == .canceledLogin { return true }
        return false
    }
}
