import SwiftUI
import SwiftData
import AVFoundation

/// Configurazione iniziale. Primo setup dell'account (`full`): benvenuto → nome e cognome → anno di
/// nascita → nome da spotter → fotocamera → posizione → Community → statistiche → foto → pronto.
/// Con l'account già pronto solo le domande senza risposta su questo telefono. Non si salta;
/// rifiutare un permesso o un consenso non blocca. Ordine dei passi in `SetupStep.sequence`.
struct ProfileSetupFlow: View {
    let account: ProfileAccount
    private let full: Bool
    private let onFinished: () -> Void

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.modelContext) private var context
    @State private var step: SetupStep
    /// Fotografate all'inizio: rispondere non toglie pagine da sotto.
    @State private var pending: SetupPending
    @State private var checker: UsernameChecker
    @State private var location = LocationManager()
    /// Prompt posizione già richiesto: un secondo tocco va avanti comunque.
    @State private var askedLocation = false
    @State private var working = false
    @State private var errorMessage: String?
    @State private var firstName: String
    @State private var lastName: String
    @AppStorage(AgeGate.birthYearKey(for: AppServices.auth.state.userId)) private var storedBirthYear = 0
    @State private var birthYear = AgeGate.storedBirthYear
    @FocusState private var nameFocused: Bool
    @FocusState private var realNameFocus: RealNameField?

    private var steps: [SetupStep] {
        SetupStep.sequence(full: full, pending: pending,
                           canJoinCommunity: AgeGate.canJoinCommunity(birthYear: storedBirthYear))
    }
    private var index: Int { steps.firstIndex(of: step) ?? 0 }

    init(account: ProfileAccount, full: Bool = true, onFinished: @escaping () -> Void = {}) {
        self.account = account
        self.full = full
        self.onFinished = onFinished
        let pending = SetupPending.current(userId: AppServices.auth.state.userId)
        _pending = State(initialValue: pending)
        _step = State(initialValue: SetupStep.sequence(
            full: full, pending: pending,
            canJoinCommunity: AgeGate.canJoinCommunity(birthYear: AgeGate.storedBirthYear)
        ).first ?? .done)
        // Con Google nome e cognome arrivano già da Clerk: precompilati.
        let known = AppServices.auth.personName
        _firstName = State(initialValue: known?.first ?? "")
        _lastName = State(initialValue: known?.last ?? "")
        _checker = State(initialValue: UsernameChecker(current: account.username))
    }

    var body: some View {
        ZStack {
            CSColor.base.ignoresSafeArea()
            // Puntini neutri, uguali in tutti i passi: il colore sta nelle carte e nell'accent.
            DottedBackdrop(tint: CSColor.inkSecondary).ignoresSafeArea()

            VStack(spacing: 0) {
                backBar
                pager
                bottomBar
            }
        }
        .onChange(of: step, initial: true) { _, new in
            AppServices.errors.metric(count: "setup.step", attributes: ["step": .string(new.rawValue)])
        }
        // Posizione: si avanza quando arriva la risposta al prompt, qualunque sia.
        .onChange(of: location.status) { _, status in
            guard step == .location, askedLocation, status != .notDetermined else { return }
            next()
        }
        // Ai passi con campi la tastiera si apre a transizione finita.
        .task(id: step) {
            guard step == .realName || step == .username else { return }
            try? await Task.sleep(for: .milliseconds(350))
            guard !Task.isCancelled else { return }
            if step == .username {
                nameFocused = true
            } else if firstName.isEmpty {
                realNameFocus = .first
            } else if lastName.isEmpty {
                realNameFocus = .last
            }
        }
    }

    // MARK: - Struttura

    /// Freccia indietro (dalla seconda pagina) e avanzamento a segmenti; sulla prima
    /// la freccia resta come spazio vuoto.
    private var backBar: some View {
        HStack {
            Button {
                go(to: steps[max(index - 1, 0)])
            } label: {
                Image(systemName: "chevron.left")
                    .font(CSFont.title(17))
                    .foregroundStyle(CSColor.ink)
                    .frame(width: CSSize.minTap, height: CSSize.minTap)
                    .glassEffect(.regular, in: .circle)
                    .contentShape(.circle)
            }
            .buttonStyle(CSPressStyle())
            .accessibilityLabel("Indietro")
            .opacity(index == 0 ? 0 : 1)
            .disabled(index == 0 || working)
            .accessibilityHidden(index == 0)
            Spacer()
            progressIndicator
            Spacer()
            // Stessa larghezza della freccia: l'indicatore resta centrato.
            Color.clear.frame(width: CSSize.minTap, height: CSSize.minTap)
        }
        .padding(.horizontal, CSSpace.lg)
        .padding(.top, CSSpace.sm)
    }

    /// Un segmento per passo: accent per quelli fatti e per l'attuale (il benvenuto è a zero).
    private var progressIndicator: some View {
        let total = full ? steps.count - 1 : steps.count
        let current = full ? index : index + 1
        return HStack(spacing: CSSpace.xs) {
            ForEach(0..<total, id: \.self) { segment in
                Capsule()
                    .fill(segment < current ? CSColor.accent : CSColor.hairline)
                    .frame(maxWidth: CSSpace.lg)
                    .frame(height: CSSpace.xxs)
            }
        }
        .animation(reduceMotion ? nil : .smooth(duration: 0.35), value: step)
        .opacity(current == 0 ? 0 : 1)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Passo \(max(current, 1)) di \(total)")
        .accessibilityHidden(current == 0)
    }

    /// Le pagine affiancate: scorrono in orizzontale con una molla senza rimbalzo
    /// (o dissolvenza incrociata con "Riduci movimento").
    private var pager: some View {
        GeometryReader { geo in
            ZStack {
                ForEach(Array(steps.enumerated()), id: \.element) { offset, item in
                    page(item)
                        .frame(width: geo.size.width, height: geo.size.height)
                        .offset(x: reduceMotion ? 0 : CGFloat(offset - index) * geo.size.width)
                        .opacity(reduceMotion && item != step ? 0 : 1)
                        .allowsHitTesting(item == step)
                        .accessibilityHidden(item != step)
                }
            }
            .frame(width: geo.size.width, height: geo.size.height)
            .clipped()
        }
    }

    @ViewBuilder
    private func page(_ item: SetupStep) -> some View {
        switch item {
        case .welcome:
            ProfileSetupWelcomeStep()
        case .realName:
            ProfileSetupRealNameStep(
                first: $firstName,
                last: $lastName,
                focused: $realNameFocus,
                errorMessage: step == .realName ? errorMessage : nil,
                onSubmit: { if canAdvance && !working { advance() } }
            )
        case .birthYear:
            ProfileSetupBirthYearStep(year: $birthYear)
        case .username:
            ProfileSetupNameStep(
                account: account,
                checker: checker,
                focused: $nameFocused,
                errorMessage: step == .username ? errorMessage : nil,
                onSubmit: { if canAdvance && !working { advance() } }
            )
        case .camera, .location, .community, .statistics:
            ProfileSetupPermissionsStep(step: item)
        case .photo:
            ProfileSetupPhotoStep(account: account, errorMessage: step == .photo ? errorMessage : nil)
        case .done:
            ProfileSetupReadyStep(username: checker.text, avatar: account.avatar,
                                  errorMessage: step == .done ? errorMessage : nil)
        }
    }

    private var bottomBar: some View {
        VStack(spacing: CSSpace.xs) {
            // Consensi: due scelte di pari peso, niente preselezioni.
            switch step {
            case .community:
                GhostButton(title: "Sì, condividi") { answerCommunity(true) }
                GhostButton(title: "No, non condividere") { answerCommunity(false) }
            case .statistics:
                GhostButton(title: "Consenti statistiche anonime") { answerStatistics(.granted) }
                GhostButton(title: "Non consentire") { answerStatistics(.denied) }
            default:
                // Durante il lavoro lo spinner prende il posto del titolo.
                PrimaryButton(
                    title: working ? "" : ctaTitle,
                    icon: working ? nil : ctaIcon
                ) {
                    advance()
                }
                .disabled(!canAdvance || working)
                .opacity(canAdvance && !working ? 1 : 0.4)
                .overlay { if working { ProgressView().tint(CSColor.inkInverse) } }
                .accessibilityLabel(ctaTitle)
                .accessibilityValue(workingSpoken)
            }

            // Errore di rete: l'utente non resta mai bloccato.
            if errorMessage != nil && !working {
                Button {
                    account.skipSetupForNow()
                } label: {
                    Text("Continua più tardi")
                        .font(CSFont.body(15))
                        .foregroundStyle(CSColor.inkSecondary)
                        .frame(maxWidth: .infinity, minHeight: CSSize.minTap)
                        .contentShape(.rect)
                }
                .buttonStyle(CSPressStyle())
            }
        }
        .padding(.horizontal, CSSpace.xl)
        .padding(.top, CSSpace.md)
        .safeAreaPadding(.bottom, CSSpace.md)
    }

    private var ctaTitle: LocalizedStringKey {
        switch step {
        case .welcome: "Iniziamo"
        case .photo: account.avatar != nil ? "Continua" : "Salta per ora"
        case .done: "Entra in CarSpot"
        default: "Continua"
        }
    }
    private var workingSpoken: LocalizedStringKey { working ? "In corso" : "" }
    private var ctaIcon: String { step == .done ? "flag.checkered" : "arrow.right" }
    private var canAdvance: Bool {
        switch step {
        case .realName: ProfileSetupRealNameStep.isValid(first: firstName, last: lastName)
        case .birthYear: birthYear > 0
        case .username: checker.canContinue
        case .photo: !account.isAvatarBusy
        default: true
        }
    }

    // MARK: - Azioni

    /// Passo successivo; dopo l'ultima domanda si esce.
    private func next() {
        let all = steps
        guard let current = all.firstIndex(of: step), current + 1 < all.count else {
            onFinished()
            return
        }
        let target = all[current + 1]
        if full, step == .camera || step == .location, target != .location { completed(.permissions) }
        go(to: target)
    }

    private func go(to target: SetupStep) {
        nameFocused = false
        realNameFocus = nil
        errorMessage = nil
        withAnimation(reduceMotion ? .easeInOut(duration: 0.25) : .spring(duration: 0.45, bounce: 0)) {
            step = target
        }
    }

    private func advance() {
        errorMessage = nil
        switch step {
        case .welcome: completed(.welcome); next()
        case .realName: saveRealName()
        case .birthYear:
            storedBirthYear = birthYear
            // Anno corretto sotto i 14 dopo un "Sì": la condivisione si spegne.
            let userId = AppServices.auth.state.userId
            if !AgeGate.canJoinCommunity(birthYear: birthYear), CommunitySharing.isEnabled(userId: userId) {
                CommunitySharing.setEnabled(false, userId: userId)
            }
            if full { completed(.birthYear) }
            next()
        case .username: saveName()
        case .camera: askCamera()
        case .location: askLocation()
        case .community, .statistics: break // rispondono i due pulsanti
        case .photo: completed(.photo); next()
        case .done: finish()
        }
    }

    private func askCamera() {
        guard AVCaptureDevice.authorizationStatus(for: .video) == .notDetermined else { return next() }
        working = true
        Task {
            let granted = await AVCaptureDevice.requestAccess(for: .video)
            AppServices.analytics.track(.permissionAnswered(permission: .camera, granted: granted))
            working = false
            next()
        }
    }

    private func askLocation() {
        guard location.status == .notDetermined, !askedLocation else { return next() }
        askedLocation = true
        location.request()
    }

    private func answerCommunity(_ share: Bool) {
        CommunitySharing.answer(share, userId: AppServices.auth.state.userId)
        AppServices.analytics.track(.settingChanged(setting: "community_sharing", value: share ? "on" : "off", origin: "setup"))
        next()
    }

    private func answerStatistics(_ consent: AnalyticsConsent) {
        // Dopo la transizione: col consenso partono Sentry e Firebase, sincroni sul main thread.
        Task {
            try? await Task.sleep(for: .milliseconds(500))
            AppServices.analytics.setConsent(consent)
            if consent == .granted { AppServices.analytics.track(.consentGiven(granted: true, origin: "setup")) }
        }
        next()
    }

    /// Passo del setup finito (per il funnel). Il passo foto conta anche se saltato:
    /// chi la imposta lo dice `avatar_updated`.
    private func completed(_ step: AnalyticsSetupStep) {
        AppServices.analytics.track(.setupStepCompleted(step: step))
    }

    /// Nome e cognome vanno solo in Clerk. Se non cambiano rispetto a Clerk non c'è rete;
    /// in caso di errore resta il pulsante "Continua più tardi" (mai bloccati).
    private func saveRealName() {
        guard ProfileSetupRealNameStep.isValid(first: firstName, last: lastName) else { return }
        let first = firstName.trimmingCharacters(in: .whitespacesAndNewlines)
        let last = lastName.trimmingCharacters(in: .whitespacesAndNewlines)
        if AppServices.auth.personName == PersonName(first: first, last: last) {
            completed(.realName)
            next()
            return
        }
        working = true
        Task {
            defer { working = false }
            do {
                try await AppServices.auth.updatePersonName(first: first, last: last)
                AppServices.errors.metric(count: "profile.edit", attributes: ["field": "name", "origin": "setup"])
                AppServices.analytics.track(.realNameUpdated(origin: "setup"))
                AnalyticsProfileSync.refresh(in: context)
                completed(.realName)
                next()
            } catch {
                errorMessage = AppError.shown(for: error, fallback: .saveRealNameFailed)
            }
        }
    }

    private func saveName() {
        guard checker.canContinue else { return }
        if checker.status == .unchanged {
            completed(.username)
            next()
            return
        }
        let value = checker.text
        working = true
        Task {
            defer { working = false }
            do {
                try await account.saveUsername(value)
                AppServices.errors.metric(count: "profile.edit", attributes: ["field": "username", "origin": "setup"])
                checker.markSaved()
                completed(.username)
                next()
            } catch ProfileAccountError.usernameTaken {
                checker.markTaken()
            } catch {
                errorMessage = AppError.shown(for: error, fallback: .saveNameFailed)
            }
        }
    }

    private func finish() {
        guard full else { return onFinished() }
        working = true
        Task {
            defer { working = false }
            do {
                try await account.completeOnboarding()
                AppServices.analytics.track(.profileSetupCompleted)
                // RootGate vede `needsSetup == false` e passa all'app.
                onFinished()
            } catch {
                errorMessage = AppError.shown(for: error, fallback: .completeSetupFailed)
            }
        }
    }
}

// MARK: - Scaffold condiviso delle pagine

/// Intestazione (eyebrow + titolo + sottotitolo) e contenuto, centrati e scrollabili
/// (tastiera e Dynamic Type grandi non tagliano nulla).
struct ProfileSetupPage<Content: View>: View {
    /// Logo sopra il testo: apre e chiude il setup.
    var showsBrand = false
    /// Etichetta sopra il titolo; i passi non la usano (il passo lo dice la barra in alto).
    var eyebrow: LocalizedStringKey? = nil
    var title: LocalizedStringKey
    /// Riga opzionale sotto il titolo (es. l'handle "@nome"), su una sola riga.
    var handle: String? = nil
    var subtitle: LocalizedStringKey
    @ViewBuilder var content: Content

    var body: some View {
        GeometryReader { geo in
            ScrollView {
                VStack(spacing: CSSpace.xl) {
                    VStack(spacing: CSSpace.sm) {
                        if showsBrand {
                            BrandMark(width: 72).padding(.bottom, CSSpace.sm)
                        }
                        if let eyebrow { Text(eyebrow).eyebrow(CSColor.accent) }
                        Text(title)
                            .font(CSFont.display(32))
                            .multilineTextAlignment(.center)
                            .foregroundStyle(CSColor.ink)
                            .accessibilityAddTraits(.isHeader)
                        if let handle {
                            Text(handle)
                                .font(CSFont.display(26))
                                .foregroundStyle(CSColor.accent)
                                .lineLimit(1)
                                .minimumScaleFactor(0.5)
                        }
                        Text(subtitle)
                            .font(CSFont.body(15))
                            .multilineTextAlignment(.center)
                            .foregroundStyle(CSColor.inkSecondary)
                            .padding(.horizontal, CSSpace.md)
                    }
                    content
                }
                .padding(.horizontal, CSSpace.lg)
                .frame(maxWidth: .infinity, minHeight: geo.size.height)
            }
            .scrollBounceBehavior(.basedOnSize)
            .scrollDismissesKeyboard(.interactively)
        }
    }
}

// MARK: - Pronto

private struct ProfileSetupReadyStep: View {
    var username: String
    var avatar: AvatarRef?
    var errorMessage: String?

    var body: some View {
        ProfileSetupPage(
            showsBrand: true,
            title: "Sei pronto",
            handle: "@\(username)",
            subtitle: "Inquadra la prima auto che ti colpisce: diventerà la tua prima carta."
        ) {
            VStack(spacing: CSSpace.md) {
                if avatar != nil {
                    UserAvatar(size: 96, name: username, avatar: avatar)
                }
                if let errorMessage {
                    Text(errorMessage)
                        .font(CSFont.caption(13))
                        .foregroundStyle(CSColor.danger)
                        .multilineTextAlignment(.center)
                }
            }
        }
    }
}

#Preview {
    ProfileSetupFlow(account: ProfileAccount())
}
