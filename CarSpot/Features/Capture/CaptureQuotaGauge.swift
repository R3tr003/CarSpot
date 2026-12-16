import SwiftUI

/// Indicatore delle catture usate oggi e questa settimana (tab Cattura).
struct CaptureQuotaGauge: View {
    private let store = CaptureQuotaStore.shared

    var body: some View {
        let usage = store.usage
        Surface(.group) {
            VStack(alignment: .leading, spacing: CSSpace.md) {
                row("Oggi", a11y: "Catture di oggi", used: usage.usedToday,
                    limit: usage.dailyLimit, fraction: usage.dailyFraction)
                row("Questa settimana", a11y: "Catture della settimana", used: usage.usedThisWeek,
                    limit: usage.weeklyLimit, fraction: usage.weeklyFraction)
                if let date = usage.resetsAt {
                    Text("Di nuovo disponibili \(date.formatted(.relative(presentation: .named).locale(.app)))")
                        .font(CSFont.caption(12)).foregroundStyle(CSColor.inkSecondary)
                }
                if AppServices.pro.isPro {
                    Text("Pro").eyebrow(CSColor.accent)
                } else {
                    GhostButton(title: "Passa a Pro: 5× catture e niente annunci") {
                        AppServices.pro.presentPaywall(source: "capture_gauge")
                    }
                }
            }
        }
    }

    private func row(_ title: LocalizedStringKey, a11y: LocalizedStringKey, used: Int, limit: Int,
                     fraction: Double) -> some View {
        VStack(alignment: .leading, spacing: CSSpace.xs) {
            HStack(alignment: .firstTextBaseline) {
                Text(title).eyebrow()
                Spacer()
                if fraction >= 1 {
                    Text("Finite").font(CSFont.numeric(15)).foregroundStyle(CSColor.ink)
                } else {
                    Text("\(Int((fraction * 100).rounded()))%")
                        .font(CSFont.numeric(15)).foregroundStyle(CSColor.ink)
                }
                Text("\(used) di \(limit)")
                    .font(CSFont.caption(12)).foregroundStyle(CSColor.inkSecondary).monospacedDigit()
            }
            GeometryReader { geo in
                ZStack(alignment: .leading) {
                    Capsule().fill(CSColor.nested)
                    Capsule().fill(CSColor.accent).frame(width: geo.size.width * fraction)
                }
            }
            .frame(height: 6)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(a11y)
        .accessibilityValue("\(used) di \(limit)")
    }
}

/// Pannello sopra la fotocamera quando il limite di catture è raggiunto.
struct CaptureLimitPanel: View {
    private let usage = CaptureQuotaStore.shared.usage

    private var isWeekly: Bool { usage.usedThisWeek >= usage.weeklyLimit }

    var body: some View {
        GlassPanel(cornerRadius: CSRadius.md) {
            VStack(spacing: CSSpace.sm) {
                Text(isWeekly ? "Catture finite per questa settimana" : "Catture finite per oggi")
                    .font(CSFont.title(17)).foregroundStyle(CSColor.ink)
                    .multilineTextAlignment(.center)
                if let date = usage.resetsAt {
                    Text("Di nuovo disponibili \(date.formatted(.relative(presentation: .named).locale(.app)))")
                        .font(CSFont.caption(13)).foregroundStyle(CSColor.inkSecondary)
                        .multilineTextAlignment(.center)
                }
                if !AppServices.pro.isPro {
                    PrimaryButton(title: "Passa a Pro") {
                        AppServices.pro.presentPaywall(source: "capture_limit")
                    }
                }
            }
        }
        // Una volta sola alla comparsa.
        .task {
            AppServices.analytics.track(.captureLimitReached(period: isWeekly ? "week" : "day",
                                                             isPro: AppServices.pro.isPro))
        }
    }
}
