import SwiftUI
import RevenueCatUI
import SwiftData
import AVFoundation
import CoreLocation
import os

/// Impostazioni (dal menu dell'avatar): lista nativa raggruppata, come le app di sistema.
/// Account, privacy, permessi, lingua, informazioni ed uscita.
struct SettingsView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.openURL) private var openURL
    @Environment(\.scenePhase) private var scenePhase
    @Environment(SyncService.self) private var sync: SyncService?
    @Environment(ProfileAccount.self) private var account: ProfileAccount?

    @State private var consent = AppServices.analytics.consent
    @State private var locationStatus = CLLocationManager().authorizationStatus
    @State private var cameraStatus = AVCaptureDevice.authorizationStatus(for: .video)
    @State private var isSigningOut = false
    @State private var showSignOutDialog = false
    /// Elementi non ancora nel cloud trovati al logout (> 0 = chiede conferma).
    @State private var unsyncedCount = 0
    @State private var showUnsyncedAlert = false
    @State private var showSignOutError = false
    @State private var showDeleteDialog = false
    @State private var isDeleting = false
    @State private var deleteErrorMessage: String?
    @State private var showManageSubscription = false
    @AppStorage(AppAppearance.storageKey) private var appearance = AppAppearance.dark
    /// Opt-in Community: solo lettura qui, si scrive con `SyncService.setCommunitySharing`.
    @AppStorage(CommunitySharing.enabledKey(for: AppServices.auth.state.userId)) private var communitySharing = false
    @AppStorage(AgeGate.birthYearKey(for: AppServices.auth.state.userId)) private var birthYear = 0
    private let auth = AppServices.auth
    private var showDeleteError: Binding<Bool> {
        Binding(get: { deleteErrorMessage != nil }, set: { if !$0 { deleteErrorMessage = nil } })
    }

    var body: some View {
        NavigationStack {
            List {
                accountSection
                proSection
                privacySection
                communitySection
                permissionsSection
                generalSection
                if auth.state != .signedOut { signOutSection }
                if auth.state != .guest { deleteSection }
            }
            .scrollContentBackground(.hidden)
            .background(CSColor.base)
            .navigationTitle("Impostazioni")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button { dismiss() } label: { Image(systemName: "xmark") }
                        .accessibilityLabel("Chiudi")
                }
            }
        }
        .tint(CSColor.accent)
        // Rientrando dalle Impostazioni di sistema i permessi possono essere cambiati.
        .onChange(of: scenePhase) { _, phase in
            guard phase == .active else { return }
            cameraStatus = AVCaptureDevice.authorizationStatus(for: .video)
            locationStatus = CLLocationManager().authorizationStatus
        }
        .csActionSheet("Vuoi uscire?",
                       message: "Le carte già sincronizzate restano nel cloud: le ritrovi al prossimo accesso.",
                       isPresented: $showSignOutDialog,
                       actions: [CSSheetAction(title: "Esci", role: .destructive) { startSignOut() }])
        .alert("Dati non sincronizzati", isPresented: $showUnsyncedAlert) {
            Button("Esci comunque", role: .destructive) { signOut() }
            Button("Annulla", role: .cancel) {}
        } message: {
            // Singolare/plurale: varianti nel catalogo.
            Text("Hai \(unsyncedCount) elementi non ancora salvati nel cloud. Se esci ora li perdi.")
        }
        .alert("Uscita non riuscita", isPresented: $showSignOutError) {
            Button("OK", role: .cancel) {}
        } message: {
            Text("Non sono riuscito a uscire. Riprova.")
        }
        .csActionSheet("Eliminare l'account?",
                       message: "Le tue carte, le foto e i progressi vengono cancellati per sempre, dal telefono e dal cloud. Non si può annullare.",
                       isPresented: $showDeleteDialog,
                       actions: [CSSheetAction(title: "Elimina account", role: .destructive) { deleteAccount() }])
        .alert("Eliminazione non riuscita", isPresented: showDeleteError) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(deleteErrorMessage ?? "")
        }
    }

    // MARK: - Sezioni

    private var accountSection: some View {
        Section("Account") {
            HStack(spacing: CSSpace.md) {
                UserAvatar(size: 48, name: account?.username ?? "", avatar: account?.avatar)
                VStack(alignment: .leading, spacing: CSSpace.xxs) {
                    Text((auth.personName?.fullName).flatMap { $0.isEmpty ? nil : $0 } ?? String(localized: "Spotter"))
                        .font(CSFont.title(17))
                        .foregroundStyle(CSColor.ink)
                    if let username = account?.username, !username.isEmpty {
                        Text(verbatim: "@\(username)")
                            .font(CSFont.caption())
                            .foregroundStyle(CSColor.inkSecondary)
                    }
                }
            }
            .padding(.vertical, CSSpace.xxs)
            .accessibilityElement(children: .combine)

            NavigationLink {
                PersonNameEditor()
            } label: {
                LabeledContent("Nome e cognome", value: auth.personName?.fullName ?? "")
            }

        }
    }

    /// In fondo, da sola: l'azione più grave della schermata.
    private var deleteSection: some View {
        Section {
            Button(role: .destructive) {
                showDeleteDialog = true
            } label: {
                HStack {
                    Text("Elimina account")
                    Spacer()
                    if isDeleting { ProgressView() }
                }
            }
            .disabled(isDeleting || isSigningOut)
        }
    }

    /// Pro: stato e gestione per chi c'è già, paywall per gli altri.
    private var proSection: some View {
        Section {
            if AppServices.pro.isPro {
                LabeledContent("CarSpot Pro", value: String(localized: "Attivo"))
                    .foregroundStyle(CSColor.ink)
                Button("Gestisci abbonamento") { showManageSubscription = true }
                    .foregroundStyle(CSColor.ink)
            } else {
                Button {
                    AppServices.pro.presentPaywall(source: "settings")
                } label: {
                    LabeledContent("Passa a CarSpot Pro") {
                        Text("5× catture, niente annunci").foregroundStyle(CSColor.inkSecondary)
                    }
                }
                .foregroundStyle(CSColor.accent)
            }
        }
        // Customer Center di RevenueCat: disdetta con questionario, cambio piano, rimborsi, supporto
        // (si configura dal pannello RevenueCat, sezione Customer Center).
        .presentCustomerCenter(isPresented: $showManageSubscription)
    }

    private var privacySection: some View {
        Section {
            Toggle("Statistiche anonime", isOn: Binding(
                get: { consent == .granted },
                set: { on in
                    let value: AnalyticsConsent = on ? .granted : .denied
                    // Spegnere le statistiche chiude Sentry: l'evento va prima. Accendendole
                    // Sentry parte solo dopo, quindi l'evento va dopo.
                    if !on {
                        AppServices.analytics.track(.analyticsDisabled)
                        Self.trackAnalyticsToggle(on: false)
                    }
                    AppServices.analytics.setConsent(value)
                    if on {
                        AppServices.analytics.track(.consentGiven(granted: true, origin: "settings"))
                        Self.trackAnalyticsToggle(on: true)
                    }
                    consent = value
                }
            ))
            Picker("Anno di nascita", selection: $birthYear) {
                Text("Non indicato").tag(0)
                ForEach(AgeGate.selectableYears(), id: \.self) { year in
                    Text(verbatim: String(year)).tag(year)
                }
            }
            .pickerStyle(.menu)
            .foregroundStyle(CSColor.ink)
            .onChange(of: birthYear) { _, year in Self.trackSetting("birth_year", year > 0 ? "set" : "cleared") }
            if AppServices.ads.privacyOptionsRequired {
                Button("Privacy annunci") {
                    Task { await AppServices.ads.showPrivacyOptions() }
                }
                .foregroundStyle(CSColor.ink)
            }
        } header: {
            Text("Privacy")
        } footer: {
            Text("Ci dicono come viene usata l'app e ci avvisano degli errori. Mai foto, targhe o posizione.")
        }
    }

    private var communitySection: some View {
        Section {
            Toggle("Mostra i miei spot nella Community", isOn: Binding(
                get: { communitySharing },
                set: { on in
                    if let sync {
                        Task { await sync.setCommunitySharing(on) }
                    } else {
                        CommunitySharing.setEnabled(on, userId: auth.state.userId)
                    }
                    communitySharing = on
                    Self.trackSetting("community_sharing", on ? "on" : "off")
                }
            ))
            // Sotto i 14 anni (o senza anno) si può solo spegnere.
            .disabled(!communitySharing && !AgeGate.canJoinCommunity(birthYear: AgeGate.storedBirthYear))
        } footer: {
            if communitySharing || AgeGate.canJoinCommunity(birthYear: AgeGate.storedBirthYear) {
                Text("Gli altri vedono le auto che catturi da ora in poi, in un punto approssimato a circa \(Int(CommunityCell.sizeMeters)) m. Il punto esatto resta sul tuo iPhone. Spegnendo, togliamo quelli già condivisi.")
            } else {
                Text("La Community è dai 14 anni in su.")
            }
        }
    }

    private static func trackSetting(_ setting: String, _ value: String) {
        AppServices.analytics.track(.settingChanged(setting: setting, value: value, origin: "settings"))
    }

    private static func trackAnalyticsToggle(on: Bool) {
        AppServices.errors.metric(count: "settings.toggle",
                                  attributes: ["setting": "analytics", "value": on ? "on" : "off"])
    }

    private var permissionsSection: some View {
        Section {
            permissionRow("Fotocamera", systemImage: "camera.fill", granted: cameraStatus == .authorized,
                          undecided: cameraStatus == .notDetermined)
            permissionRow("Posizione", systemImage: "location.fill",
                          granted: locationStatus == .authorizedWhenInUse || locationStatus == .authorizedAlways,
                          undecided: locationStatus == .notDetermined)
        } header: {
            Text("Permessi")
        } footer: {
            Text("Si cambiano nelle Impostazioni di iPhone. Al nostro server arrivano solo la zona e, se condividi con la Community, una cella di circa 50 m.")
        }
    }

    /// Accento: quattro preset + selettore di sistema con tutti i colori (griglia, spettro,
    /// cursori). Il colore libero passa da `AccentChoice.readable`: resta leggibile.
    private var accentRow: some View {
        let store = AccentStore.shared
        return LabeledContent("Accento") {
            HStack(spacing: 0) {
                ForEach(AccentChoice.allCases) { choice in
                    let selected = store.customHex == nil && store.choice == choice
                    Button {
                        store.choice = choice
                        AppServices.errors.metric(count: "settings.toggle",
                                                  attributes: ["setting": "accent", "value": .string(choice.rawValue)])
                        Self.trackSetting("accent", choice.rawValue)
                    } label: {
                        Circle()
                            .fill(choice.color)
                            .frame(width: 26, height: 26)
                            .overlay {
                                // Anello sulla scelta corrente: si vede anche con l'accento Grafite.
                                if selected { Circle().strokeBorder(CSColor.ink, lineWidth: 2).padding(-5) }
                            }
                            .frame(width: CSSize.minTap, height: CSSize.minTap)
                            .contentShape(.rect)
                    }
                    .buttonStyle(CSPressStyle())
                    .accessibilityLabel(choice.title)
                    .accessibilityAddTraits(selected ? .isSelected : [])
                }
                ColorPicker("Colore personalizzato", selection: customAccent, supportsOpacity: false)
                    .labelsHidden()
                    .overlay {
                        if store.customHex != nil {
                            Circle().strokeBorder(CSColor.ink, lineWidth: 2).frame(width: 36, height: 36)
                                .allowsHitTesting(false)
                        }
                    }
                    .frame(width: CSSize.minTap, height: CSSize.minTap)
                    .accessibilityAddTraits(store.customHex != nil ? .isSelected : [])
            }
        }
        .foregroundStyle(CSColor.ink)
        .sensoryFeedback(.selection, trigger: store.choice)
        // Il selettore libero cambia a ogni trascinamento: si conta solo il passaggio al colore libero.
        .onChange(of: store.customHex != nil) { _, custom in
            if custom { Self.trackSetting("accent", "custom") }
        }
    }

    /// Il selettore mostra il colore scelto così com'è; l'app usa la sua versione leggibile.
    private var customAccent: Binding<Color> {
        let store = AccentStore.shared
        return Binding {
            store.customHex.map { Color(hex: $0) } ?? store.choice.color
        } set: { color in
            var (r, g, b): (CGFloat, CGFloat, CGFloat) = (0, 0, 0)
            UIColor(color).getRed(&r, green: &g, blue: &b, alpha: nil)
            let byte = { (c: CGFloat) in UInt32((min(max(c, 0), 1) * 255).rounded()) }
            let hex = byte(r) << 16 | byte(g) << 8 | byte(b)
            // Il selettore riscrive il colore che gli si passa (anche dopo il tocco di un preset,
            // letto in una sola variante chiaro/scuro): solo un colore diverso è una scelta vera.
            let shown = store.customHex.map { [$0] } ?? [store.choice.hexes.light, store.choice.hexes.dark]
            guard !shown.contains(where: { AccentChoice.isClose($0, hex) }) else { return }
            store.customHex = hex
        }
    }

    private var generalSection: some View {
        Section("Generali") {
            Picker("Aspetto", selection: $appearance) {
                ForEach(AppAppearance.allCases) { Text($0.title).tag($0) }
            }
            .foregroundStyle(CSColor.ink)
            .onChange(of: appearance) { _, value in
                AppServices.errors.metric(count: "settings.toggle",
                                          attributes: ["setting": "appearance", "value": .string(value.rawValue)])
                Self.trackSetting("appearance", value.rawValue)
            }
            accentRow
            Button(action: openSystemSettings) {
                LabeledContent("Lingua", value: languageName)
            }
            .foregroundStyle(CSColor.ink)
            LabeledContent("Versione", value: appVersion)
            // Attribuzione dei confini dei quartieri, dovuta dalle licenze.
            NavigationLink("Fonti dei dati") { DataSourcesView() }
                .foregroundStyle(CSColor.ink)
        }
    }

    private var signOutSection: some View {
        Section {
            Button(role: .destructive) {
                showSignOutDialog = true
            } label: {
                HStack {
                    Text("Esci")
                    Spacer()
                    if isSigningOut { ProgressView() }
                }
            }
            .disabled(isSigningOut || isDeleting)
        }
    }

    // MARK: - Righe

    private func permissionRow(_ title: LocalizedStringKey, systemImage: String,
                               granted: Bool, undecided: Bool) -> some View {
        Button(action: openSystemSettings) {
            HStack {
                Label(title, systemImage: systemImage)
                    .foregroundStyle(CSColor.ink)
                Spacer()
                Text(granted ? "Consentito" : (undecided ? "Da chiedere" : "Negato"))
                    .foregroundStyle(granted ? CSColor.inkSecondary : CSColor.danger)
                Image(systemName: "arrow.up.right")
                    .font(CSFont.caption(12))
                    .foregroundStyle(CSColor.inkTertiary)
                    .accessibilityHidden(true)
            }
        }
        .accessibilityHint("Apre le Impostazioni di iPhone")
    }

    // MARK: - Dati

    /// Lingua in cui gira l'app, nel suo stesso idioma ("Italiano", "English").
    private var languageName: String {
        let locale = Locale.app
        let code = locale.language.languageCode?.identifier ?? "it"
        return locale.localizedString(forLanguageCode: code)?.localizedCapitalized ?? code
    }

    private var appVersion: String {
        let info = Bundle.main.infoDictionary
        let version = info?["CFBundleShortVersionString"] as? String ?? "–"
        let build = info?["CFBundleVersion"] as? String ?? "–"
        return "\(version) (\(build))"
    }

    /// Pagina dell'app nelle Impostazioni di iPhone (permessi e lingua dell'app).
    private func openSystemSettings() {
        guard let url = URL(string: UIApplication.openSettingsURLString) else { return }
        openURL(url)
    }

    // MARK: - Uscita

    /// Dopo la conferma: prima si prova a inviare ciò che è in attesa; se resta qualcosa
    /// si chiede un'ulteriore conferma, altrimenti si esce.
    private func startSignOut() {
        guard !isSigningOut else { return }
        isSigningOut = true
        let sync = sync
        Task {
            let left = await sync?.flushPending() ?? 0
            if left > 0 {
                unsyncedCount = left
                showUnsyncedAlert = true
                isSigningOut = false
            } else {
                signOut()
            }
        }
    }

    /// Esce e toglie dal telefono carte e progressi (restano nel cloud).
    /// `signed_out` + reset di analytics li fa RootGate al cambio di stato.
    private func signOut() {
        isSigningOut = true
        let auth = auth
        let sync = sync
        Task {
            defer { isSigningOut = false }
            do {
                try await auth.signOut()
                sync?.signedOutExplicitly()
            } catch {
                Logger(subsystem: "com.carspot.andrea.app", category: "settings")
                    .error("Uscita non riuscita: \(error.localizedDescription, privacy: .public)")
                showSignOutError = true
            }
        }
    }

    // MARK: - Eliminazione account

    /// Elimina l'account (Clerk; il webhook `user.deleted` ripulisce Supabase), poi toglie
    /// i dati locali come all'uscita. Il cambio di stato riporta al login via RootGate.
    private func deleteAccount() {
        guard !isDeleting else { return }
        isDeleting = true
        let auth = auth
        let sync = sync
        Task {
            defer { isDeleting = false }
            do {
                // Prima della cancellazione: dopo, la sessione e il consenso di questo
                // utente non ci sono più. Il reset analytics lo fa RootGate al logout.
                AppServices.analytics.track(.accountDeleted)
                try await auth.deleteAccount()
                sync?.signedOutExplicitly()
            } catch {
                deleteErrorMessage = AppError.shown(
                    for: error,
                    fallback: .custom(String(localized: "Non sono riuscito a eliminare l'account. Riprova.")))
            }
        }
    }
}

/// Modifica di nome e cognome (privati, salvati solo in Clerk).
struct PersonNameEditor: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var context
    @State private var first = AppServices.auth.personName?.first ?? ""
    @State private var last = AppServices.auth.personName?.last ?? ""
    @State private var saving = false
    @State private var errorMessage: String?

    private var trimmedFirst: String { first.trimmingCharacters(in: .whitespacesAndNewlines) }
    private var trimmedLast: String { last.trimmingCharacters(in: .whitespacesAndNewlines) }
    private var canSave: Bool { !trimmedFirst.isEmpty && !trimmedLast.isEmpty && !saving }

    var body: some View {
        List {
            Section {
                TextField("Nome", text: $first)
                    .textContentType(.givenName)
                    .textInputAutocapitalization(.words)
                TextField("Cognome", text: $last)
                    .textContentType(.familyName)
                    .textInputAutocapitalization(.words)
            } footer: {
                if let errorMessage {
                    Text(errorMessage).foregroundStyle(CSColor.danger)
                } else {
                    Text("Resta privato: non lo vedono gli altri spotter.")
                }
            }
        }
        .scrollContentBackground(.hidden)
        .background(CSColor.base)
        .navigationTitle("Nome e cognome")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .confirmationAction) {
                Button("Salva", action: save)
                    .disabled(!canSave || saving)
                    .opacity(saving ? 0 : 1)
                    .overlay { if saving { ProgressView() } }
            }
        }
    }

    private func save() {
        saving = true
        errorMessage = nil
        Task {
            defer { saving = false }
            do {
                try await AppServices.auth.updatePersonName(first: trimmedFirst, last: trimmedLast)
                AppServices.errors.metric(count: "profile.edit", attributes: ["field": "name", "origin": "settings"])
                AppServices.analytics.track(.realNameUpdated(origin: "settings"))
                AnalyticsProfileSync.refresh(in: context)
                dismiss()
            } catch {
                errorMessage = AppError.shown(for: error, fallback: .saveRealNameFailed)
            }
        }
    }
}

#Preview("Scuro") {
    SettingsView()
        .preferredColorScheme(.dark)
}

#Preview("Chiaro") {
    SettingsView()
        .preferredColorScheme(.light)
}
