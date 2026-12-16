import SwiftUI
import os

private let reviewLog = Logger(subsystem: "com.carspot.andrea.app", category: "review")

/// Cronologia Cattura: le foto inviate in verifica e non ancora diventate carte.
/// Le approvate spariscono da qui: la carta arriva col pull e compare tra le catture.
struct PendingReviewsSection: View {
    /// Cambia quando si chiude la fotocamera: si ricarica (può esserci un invio nuovo).
    let refreshToken: Bool

    @Environment(SyncService.self) private var sync: SyncService?
    @Environment(\.scenePhase) private var scenePhase
    @State private var reviews: [CardReview] = []
    private let service = AppConfig.makeReviewService()

    var body: some View {
        // VStack e non Group: un Group vuoto non esiste, e il suo `.task` non partirebbe mai.
        VStack(alignment: .leading, spacing: 0) {
            if !reviews.isEmpty {
                VStack(alignment: .leading, spacing: CSSpace.xs) {
                    Text("Verifiche")
                        .font(CSFont.caption(13)).foregroundStyle(CSColor.inkSecondary)
                        .padding(.horizontal, CSSpace.xxs)
                        .accessibilityAddTraits(.isHeader)
                    Surface(.group) {
                        VStack(spacing: CSSpace.sm) {
                            ForEach(Array(reviews.enumerated()), id: \.element.id) { i, review in
                                if i > 0 { SurfaceDivider() }
                                row(review)
                            }
                        }
                    }
                }
                .padding(.top, CSSpace.md)
            }
        }
        // Anche al ritorno nell'app: nel frattempo una verifica può essere stata decisa.
        .task(id: "\(refreshToken)-\(scenePhase == .active)") {
            guard scenePhase == .active else { return }
            await refresh()
        }
    }

    private func row(_ review: CardReview) -> some View {
        HStack(spacing: CSSpace.md) {
            Image(systemName: review.status == .rejected ? "xmark.circle" : "hourglass")
                .foregroundStyle(CSColor.inkSecondary)
                .frame(width: CSSize.minTap)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: CSSpace.xxs) {
                Text(review.title).font(CSFont.body(15)).foregroundStyle(CSColor.ink).lineLimit(2)
                Text(Self.label(review.status)).font(CSFont.caption(12)).foregroundStyle(CSColor.inkSecondary)
            }
            Spacer(minLength: 0)
        }
        .frame(minHeight: CSSize.minTap)
        .accessibilityElement(children: .combine)
    }

    static func label(_ status: CardReview.Status) -> LocalizedStringKey {
        switch status {
        case .pending: "Verifica in corso"
        case .needsReview: "In revisione: la controlla una persona"
        case .rejected: "Non confermata: nessuna carta"
        case .approved: "Confermata"
        }
    }

    /// Ricarica e riprova le richieste rimaste `pending` (verifica non partita all'invio).
    /// Se una è stata approvata nel frattempo, il pull porta la carta.
    private func refresh() async {
        do {
            var mine = try await service.fetchMine()
            for i in mine.indices where mine[i].status == .pending {
                if let status = try? await service.verify(id: mine[i].id) { mine[i].status = status }
            }
            Self.reportResolutions(mine)
            let hadApproved = mine.contains { $0.status == .approved }
            reviews = Self.visible(mine)
            if hadApproved { await sync?.syncNow(force: true) }
        } catch where ErrorSummary(error).isCancellation {
            // Tab lasciata: niente da segnalare.
        } catch {
            reviewLog.error("Verifiche non caricate: \(error.localizedDescription)")
            AppServices.errors.record(error, area: .capture, step: "reviews_fetch")
        }
    }

    /// Verifiche chiuse dall'ultima volta: un evento per ciascuna (contate una volta sola).
    private static func reportResolutions(_ reviews: [CardReview]) {
        for review in reviews where review.status == .approved || review.status == .rejected {
            guard RecognitionStats.recordResolution(id: review.id, approved: review.status == .approved) else { continue }
            let end = review.reviewedAt ?? .now
            let hours = max(0, Int(end.timeIntervalSince(review.createdAt ?? review.capturedAt) / 3600))
            AppServices.analytics.track(.reviewResolved(
                status: review.status.rawValue, resolvedBy: review.resolvedBy, hoursToResolution: hours))
            AppServices.errors.metric(count: "review.resolved", attributes: [
                "status": .string(review.status.rawValue), "resolved_by": .string(review.resolvedBy ?? "unknown")])
        }
    }

    /// Da mostrare: tutto tranne le approvate (sono già carte), le rifiutate solo per 7 giorni.
    static func visible(_ reviews: [CardReview], now: Date = .now) -> [CardReview] {
        let cutoff = now.addingTimeInterval(-7 * 24 * 3600)
        return reviews.filter { $0.status != .approved && ($0.status != .rejected || $0.capturedAt >= cutoff) }
    }
}
