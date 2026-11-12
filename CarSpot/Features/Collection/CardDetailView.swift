import SwiftUI
import SwiftData

struct CardDetailView: View {
    let card: SpotCard
    /// Da dove si apre (statistiche): "collection" | "history" | "map" | "model_detail".
    var source = "collection"
    /// Per contare le copie del modello (le ripetizioni non contano).
    @Query private var stored: [StoredCard]
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(SyncService.self) private var sync: SyncService?
    @State private var motion = MotionManager()
    /// Modello del catalogo della carta, calcolato una volta (il `body` si rivaluta a ogni
    /// movimento del giroscopio).
    @State private var catalog: CardCatalogInfo?
    /// "Inclina il telefono" solo la prima volta che si apre una carta con foil.
    @AppStorage("tiltHintSeen") private var tiltHintSeen = false
    @State private var showTiltHint = false
    // "Modello sbagliato? Segnalalo": stato della carta e segnalazioni rimaste (dal server).
    private let reviews = AppConfig.makeReviewService()
    @State private var reviewState: CardCorrection.State?
    @State private var remaining: Int?
    @State private var showPicker = false
    @State private var isSending = false
    @State private var reportMessage: String?

    // Con Reduce Motion la carta resta ferma (niente foil reattivo né inclinazione).
    private var roll: Double { reduceMotion ? 0 : motion.roll }
    private var pitch: Double { reduceMotion ? 0 : motion.pitch }

    /// Copie del modello (le ripetizioni non contano): le preferite valgono per tutte.
    private var modelCopies: [StoredCard] {
        let key = CardCopies.key(make: card.make, model: card.model)
        return stored.filter { !$0.isRepeat && CardCopies.key(make: $0.make, model: $0.model) == key }
    }

    private var isFavorite: Bool { modelCopies.contains(where: \.isFavorite) }

    private var copies: Int { modelCopies.count }

    /// La carta salvata, viva: la foto ripristinata dal cloud arriva qui.
    private var liveCard: StoredCard? { stored.first { $0.id == card.id } }

    private var infoRows: [(label: LocalizedStringKey, value: String, icon: String)] {
        var rows: [(label: LocalizedStringKey, value: String, icon: String)] =
            [("Zona", card.spottedArea, "mappin.and.ellipse"),
             ("Quando", relativeDay(card.spottedDaysAgo), "clock"),
             ("Colore", card.localizedColor, "paintpalette")]
        if let reviewState {
            switch reviewState {
            case .recognized: rows.append(("Modello", String(localized: "Riconosciuta"), "sparkles"))
            case .verified: rows.append(("Modello", String(localized: "Verificata"), "checkmark.seal"))
            case .correctionPending: rows.append(("Modello", String(localized: "Segnalazione in verifica"), "hourglass"))
            }
        }
        return rows.filter { !$0.value.trimmingCharacters(in: .whitespaces).isEmpty }
    }

    var body: some View {
        ZStack {
            CSColor.panel.ignoresSafeArea()

            ScrollView {
                VStack(spacing: CSSpace.xl) {
                    SpotCardView(card: card, catalog: catalog,
                                 roll: roll, pitch: pitch, copies: copies, isFavorite: isFavorite)
                        .frame(maxWidth: 280)
                        .rotation3DEffect(.degrees(roll * 8),
                                          axis: (x: 0, y: 1, z: 0), perspective: 0.6)
                        .rotation3DEffect(.degrees(-pitch * 8),
                                          axis: (x: 1, y: 0, z: 0), perspective: 0.6)
                        .padding(.top, CSSpace.lg)

                    if showTiltHint {
                        Label("Inclina il telefono per vedere il foil", systemImage: "hand.draw")
                            .font(CSFont.caption(12))
                            .foregroundStyle(CSColor.inkSecondary)
                    }

                    shotSection

                    // Punteggi del gioco (0–100), non i CV della scheda: la carta mostra quelli.
                    Surface(.hero) {
                        VStack(alignment: .leading, spacing: CSSpace.lg) {
                            Text("Punteggi di gioco").eyebrow()
                            StatBar(label: "Prestazioni", value: card.power, tint: card.rarity.inkColor)
                            StatBar(label: "Agilità", value: card.agility, tint: card.rarity.inkColor)
                            StatBar(label: "Presenza", value: card.presence, tint: card.rarity.inkColor)
                        }
                    }

                    if let catalog {
                        ModelExcerpt(modelId: catalog.modelId, details: catalog.details, year: card.estimatedYear,
                                     showsLink: source != "model_detail")
                            .equatable()
                    }

                    reportSection
                }
                .padding(CSSpace.lg)
                .padding(.bottom, CSSpace.xxl)
            }
            .scrollIndicators(.hidden)
        }
        .navigationTitle(card.title)
        .toolbarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button {
                    let value = !isFavorite
                    for copy in modelCopies { copy.isFavorite = value }
                } label: {
                    Label(isFavorite ? "Togli dalle preferite" : "Aggiungi alle preferite",
                          systemImage: isFavorite ? "heart.fill" : "heart")
                }
                .sensoryFeedback(.selection, trigger: isFavorite)
            }
        }
        .onAppear {
            if !reduceMotion { motion.start() }
            if !tiltHintSeen && card.rarity.finish != .matte && !reduceMotion {
                showTiltHint = true
                tiltHintSeen = true
            }
            // Nome del case (es. "epica"), stabile e indipendente dalla lingua.
            AppServices.errors.metric(count: "card.view", attributes: ["rarity": .string(String(describing: card.rarity))])
            AppServices.analytics.track(.cardViewed(rarity: String(describing: card.rarity), source: source))
        }
        .onDisappear { motion.stop() }
        .task(id: CatalogStore.shared.index?.modelCount) {
            catalog = CatalogStore.shared.matcher.flatMap {
                CardCatalogInfo.resolve(make: card.make, model: card.model, year: card.year, matcher: $0)
            }
        }
        // Foto ripristinata dal cloud: si scarica quando si apre la carta.
        .task(id: card.id) { await sync?.loadPhotoIfNeeded(cardId: card.id) }
        .task(id: card.id) { await loadReviews() }
        .sheet(isPresented: $showPicker) {
            ManualModelPicker { make, model, catalogId, year in
                Task { await sendCorrection(make: make, model: model, catalogModelId: catalogId, year: year) }
            }
        }
    }

    // MARK: - Segnalazione del modello

    /// Si può segnalare: account, carta non ripetuta con la foto nel cloud, nessuna già in
    /// verifica, segnalazioni rimaste. Il server ricontrolla tutto (0019).
    private func canReport(_ live: StoredCard) -> Bool {
        !isSending && live.photoPath != nil && reviewState != nil && reviewState != .correctionPending
            && (remaining ?? 0) > 0
    }

    private func reportNote(_ live: StoredCard) -> String? {
        if let reportMessage { return reportMessage }
        if reviewState == .correctionPending { return String(localized: "Segnalazione in verifica: l'esito arriva qui.") }
        if live.photoPath == nil { return String(localized: "Potrai segnalarla quando la foto è salvata nel cloud.") }
        guard let remaining else { return nil }
        return remaining == 0
            ? String(localized: "Hai usato le segnalazioni di questa settimana.")
            : String(localized: "Ti restano \(remaining) segnalazioni questa settimana.")
    }

    /// In fondo al dettaglio: il modello è sbagliato → scegli quello giusto → va in verifica.
    @ViewBuilder private var reportSection: some View {
        if sync?.userId != nil, let live = liveCard, !live.isRepeat {
            VStack(spacing: CSSpace.sm) {
                GhostButton(title: "Modello sbagliato? Segnalalo", icon: "exclamationmark.bubble") {
                    showPicker = true
                }
                .disabled(!canReport(live))
                .opacity(canReport(live) ? 1 : 0.5)
                if let note = reportNote(live) {
                    Text(note)
                        .font(CSFont.caption(12)).monospacedDigit()
                        .foregroundStyle(CSColor.inkSecondary)
                        .multilineTextAlignment(.center)
                }
            }
        }
    }

    /// Stato della carta e conteggio settimanale; applica in locale le correzioni già approvate.
    /// Ritorna le verifiche della carta (nil se non caricate).
    @discardableResult
    private func loadReviews() async -> [CardReview]? {
        guard sync?.userId != nil else { return nil }
        let mine = try? await reviews.fetchReviews(forCard: card.id)
        let corrections = await CardCorrection.syncApproved(service: reviews, cards: stored)
        if let corrections { remaining = CardCorrection.remaining(corrections, now: .now) }
        if let mine { reviewState = CardCorrection.state(of: card.id, reviews: mine) }
        return mine
    }

    /// Modello giusto scelto: richiesta con la foto della carta, poi il verdetto. Carta e PE
    /// cambiano solo se la verifica approva, e li cambia il server.
    private func sendCorrection(make: String, model: String, catalogModelId: String?, year: Int?) async {
        guard let ownerId = sync?.userId, let live = liveCard, !isSending else { return }
        isSending = true
        defer { isSending = false }
        let review = CardReview.make(
            ownerId: ownerId, make: make, model: model, catalogModelId: catalogModelId,
            // Senza stima del modello vale l'anno della cattura, come in `sendReview`: l'anno del
            // modello sbagliato darebbe un bonus d'epoca che non c'entra.
            year: year ?? Calendar.current.component(.year, from: live.capturedAt), colorName: live.colorName, spottedArea: live.spottedArea,
            capturedAt: live.capturedAt, targetCardId: card.id)
        do {
            try await reviews.submitCorrection(review)
        } catch {
            AppServices.errors.record(error, area: .capture, step: "submit_correction")
            reportMessage = error.localizedDescription
            return
        }
        reviewState = .correctionPending
        remaining = max(0, (remaining ?? CardCorrection.weeklyLimit) - 1)
        reportMessage = nil
        let verdict = (try? await reviews.verify(id: review.id)) ?? .pending
        // Vale la riga del server: all'approvazione può diventare rifiutata (stessa auto, 0020)
        // e marca, modello e rarità sono quelli che ha deciso lui.
        let saved = await loadReviews()?.first { $0.id == review.id }
        let status = saved?.status ?? verdict
        let name = "\(saved?.make ?? make) \(saved?.model ?? model)"
        switch status {
        case .approved:
            reportMessage = String(localized: "Corretta in \(name).")
            AccessibilityNotification.Announcement(String(localized: "Verificata")).post()
            // PE cambiati sul server: il profilo si riallinea.
            Task { await sync?.syncNow(force: true) }
        case .rejected:
            reportMessage = String(localized: "Non confermata: la carta resta com'è.")
        case .pending, .needsReview:
            break
        }
    }

    // MARK: - Il tuo scatto

    /// La foto scattata (già anonimizzata) con zona, giorno e colore, sotto la carta.
    private var shotSection: some View {
        let photo = liveCard?.photo ?? card.imageData
        let pending = (liveCard?.isPhotoPending ?? card.isPhotoPending)
            && !(sync?.failedPhotos.contains(card.id) ?? false)
        return Surface(.group) {
            VStack(alignment: .leading, spacing: CSSpace.md) {
                Text("Il tuo scatto").eyebrow()
                if photo != nil || pending {
                    ShotPhoto(data: photo, isPending: pending)
                }
                let rows = infoRows
                ForEach(rows.indices, id: \.self) { i in
                    if i > 0 { SurfaceDivider() }
                    infoRow(rows[i].label, rows[i].value, rows[i].icon)
                }
            }
        }
    }

    private func infoRow(_ label: LocalizedStringKey, _ value: String, _ icon: String) -> some View {
        // Con Dynamic Type molto grande etichetta e valore vanno in colonna.
        ViewThatFits(in: .horizontal) {
            HStack(alignment: .firstTextBaseline) {
                infoLabel(label, icon)
                Spacer(minLength: CSSpace.md)
                infoValue(value, alignment: .trailing)
            }
            VStack(alignment: .leading, spacing: CSSpace.xxs) {
                infoLabel(label, icon)
                infoValue(value, alignment: .leading)
            }
        }
    }

    private func infoLabel(_ label: LocalizedStringKey, _ icon: String) -> some View {
        Label(label, systemImage: icon)
            .font(CSFont.body(15)).foregroundStyle(CSColor.inkSecondary)
    }

    private func infoValue(_ value: String, alignment: TextAlignment) -> some View {
        Text(value)
            .font(CSFont.body(15)).foregroundStyle(CSColor.ink)
            .multilineTextAlignment(alignment)
    }

    private func relativeDay(_ days: Int) -> String {
        switch days {
        case 0: return String(localized: "Oggi")
        case 1: return String(localized: "Ieri")
        default:
            // "12 giorni fa", "2 mesi fa", "1 anno fa" nella lingua dell'app.
            let formatter = RelativeDateTimeFormatter()
            formatter.locale = .app
            formatter.unitsStyle = .full
            let date = Calendar.current.date(byAdding: .day, value: -days, to: .now) ?? .now
            return formatter.localizedString(for: date, relativeTo: .now)
        }
    }
}

/// Foto dello scatto, 4:3, decodificata fuori dal main actor; skeleton mentre arriva.
private struct ShotPhoto: View {
    let data: Data?
    var isPending = false
    @State private var decoded: DecodedPhoto?
    /// Foto illeggibile: si vede il glifo invece di pulsare per sempre.
    @State private var failed = false

    var body: some View {
        Color.clear
            .aspectRatio(4 / 3, contentMode: .fit)
            .overlay {
                if let decoded {
                    Image(decorative: decoded.image, scale: 1).resizable().scaledToFill()
                } else if failed {
                    Image(systemName: "photo").font(CSFont.title(22)).foregroundStyle(albumSilhouette)
                } else {
                    SkeletonBlock(cornerRadius: CSRadius.cardPhoto).skeletonPulse()
                }
            }
            .clipShape(RoundedRectangle(cornerRadius: CSRadius.cardPhoto, style: .continuous))
            .accessibilityElement()
            .accessibilityLabel(Text("Foto dello scatto"))
            .task(id: data?.count) {
                guard let data else { decoded = nil; failed = false; return }
                decoded = await decodePhoto(data, maxPixel: 1200)
                failed = decoded == nil
            }
    }
}

#Preview {
    NavigationStack {
        CardDetailView(card: SpotCard.sample[0])
    }
    .modelContainer(for: StoredCard.self, inMemory: true)
    .preferredColorScheme(.dark)
}
