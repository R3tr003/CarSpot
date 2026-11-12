import SwiftUI
import SwiftData

/// Livello superato: la carta del livello entra con una molla, un riflesso la attraversa
/// una volta (la finitura delle carte), una vibrazione `.success`. Tocco ovunque = chiudi.
/// Niente coriandoli, aloni o numeri che contano: il numero è già quello finale.
struct LevelUpCelebration: View {
    let level: Int
    /// PE che mancano al livello dopo; nil se non noti.
    var xpToNext: Int?
    var onDone: () -> Void

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.accessibilityVoiceOverEnabled) private var voiceOver
    @State private var shown = false
    @State private var landed = false
    @State private var leaving = false
    /// Posizione del riflesso sulla carta, da -1 (fuori a sinistra) a 1 (fuori a destra).
    @State private var sheen: CGFloat = -1

    private static let cardWidth: CGFloat = 220
    private static let entrance = Animation.spring(duration: 0.6, bounce: 0.15)

    /// Movimento solo senza Reduce Motion; con VoiceOver si parte dallo stato finale.
    private var moves: Bool { !reduceMotion && !voiceOver }

    var body: some View {
        ZStack {
            CSColor.base.opacity(0.9)
                .ignoresSafeArea()
                .opacity(shown && !leaving ? 1 : 0)

            VStack(spacing: CSSpace.xl) {
                card
                    .opacity(shown && !leaving ? 1 : 0)
                    .scaleEffect(shown && !leaving || !moves ? 1 : (leaving ? 0.96 : 0.9))
                    .offset(y: shown || !moves ? 0 : 40)
                    .rotation3DEffect(.degrees(shown || !moves ? 0 : 14), axis: (x: 1, y: 0, z: 0),
                                      perspective: 0.6)

                VStack(spacing: CSSpace.xs) {
                    Text("Sei salito di livello")
                        .font(CSFont.title(22))
                        .foregroundStyle(CSColor.ink)
                        .accessibilityAddTraits(.isHeader)
                    if let xpToNext {
                        Text("\(xpToNext) PE al livello \(level + 1)")
                            .font(CSFont.body(15)).monospacedDigit()
                            .foregroundStyle(CSColor.inkSecondary)
                    }
                }
                .multilineTextAlignment(.center)
                .staggered(shown && !leaving, moves: moves, delay: 0.14)

                PrimaryButton(title: "Continua", haptic: false, action: close)
                    .frame(maxWidth: 320)
                    .staggered(shown && !leaving, moves: moves, delay: 0.21)
            }
            .padding(CSSpace.lg)
        }
        .contentShape(Rectangle())
        .onTapGesture(perform: close)
        .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
        .sensoryFeedback(.success, trigger: landed) { _, new in new }
        .accessibilityAction(.escape, close)
        .task { await play() }
    }

    // MARK: Carta

    private var card: some View {
        let shape = RoundedRectangle(cornerRadius: CSRadius.card, style: .continuous)
        return VStack(alignment: .leading, spacing: 0) {
            Text("Livello").eyebrow(CSColor.accent)
            Spacer(minLength: 0)
            Text("\(level)")
                .font(CSFont.numeric(96)).monospacedDigit()
                .foregroundStyle(CSColor.ink)
                .lineLimit(1).minimumScaleFactor(0.4)
                .frame(maxWidth: .infinity)
            Spacer(minLength: 0)
            Text("Cacciatore")
                .font(CSFont.caption(13))
                .foregroundStyle(CSColor.inkSecondary)
        }
        .padding(CSSpace.lg)
        .frame(width: Self.cardWidth, height: Self.cardWidth / 0.7)
        .background(LinearGradient(colors: [CSColor.elevated, CSColor.surface],
                                   startPoint: .top, endPoint: .bottom), in: shape)
        // Bordo acceso in alto che si spegne in basso, come le carte in griglia: mai neon.
        .overlay(shape.strokeBorder(LinearGradient(colors: [CSColor.accent.opacity(0.7), CSColor.accent.opacity(0.15)],
                                                   startPoint: .top, endPoint: .bottom), lineWidth: 1.5))
        .overlay { sheenLayer.clipShape(shape).allowsHitTesting(false) }
        .shadow(color: .black.opacity(0.35), radius: 24, y: 14)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Livello \(level)")
    }

    /// Una banda di luce diagonale che passa una volta: la finitura che prende la luce.
    private var sheenLayer: some View {
        GeometryReader { geo in
            LinearGradient(colors: [.clear, CSColor.specular.opacity(0.55), .clear],
                           startPoint: .leading, endPoint: .trailing)
                .frame(width: geo.size.width * 0.45, height: geo.size.height * 1.6)
                .rotationEffect(.degrees(18))
                .position(x: geo.size.width * (0.5 + sheen * 0.85), y: geo.size.height / 2)
        }
        .opacity(moves ? 1 : 0)
    }

    // MARK: Sequenza

    private func play() async {
        AccessibilityNotification.Announcement(String(localized: "Livello \(level) raggiunto")).post()
        guard moves else {
            withAnimation(.easeOut(duration: 0.25)) { shown = true }
            landed = true
            return
        }
        withAnimation(Self.entrance) { shown = true }
        // La vibrazione arriva quando la carta si posa, non alla partenza.
        try? await Task.sleep(for: .milliseconds(260))
        landed = true
        try? await Task.sleep(for: .milliseconds(120))
        withAnimation(.timingCurve(0.77, 0, 0.175, 1, duration: 0.9)) { sheen = 1 }
    }

    /// Interrompibile in qualunque momento: parte dallo stato attuale.
    private func close() {
        guard !leaving else { return }
        withAnimation(.easeOut(duration: 0.2)) { leaving = true } completion: { onDone() }
    }
}

private extension View {
    /// Testi in entrata dopo la carta, con un piccolo sfasamento.
    func staggered(_ visible: Bool, moves: Bool, delay: Double) -> some View {
        opacity(visible ? 1 : 0)
            .offset(y: visible || !moves ? 0 : 10)
            .animation(moves ? .spring(duration: 0.5, bounce: 0).delay(visible ? delay : 0) : .easeOut(duration: 0.25),
                       value: visible)
    }
}

// MARK: - Osservatore

extension View {
    /// Mostra `LevelUpCelebration` quando il livello del giocatore sale. `paused`: altro a
    /// schermo (fotocamera, profilo, avvio) — la festa aspetta che si chiuda.
    func levelUpCelebration(paused: Bool) -> some View {
        modifier(LevelUpWatcher(paused: paused))
    }
}

private struct LevelUpWatcher: ViewModifier {
    var paused: Bool

    @Query private var profiles: [PlayerProfile]
    @Environment(SyncService.self) private var sync: SyncService?
    /// Livello da festeggiare appena possibile.
    @State private var pending: Int?
    /// Livello in scena.
    @State private var shown: Int?

    private struct Snapshot: Equatable {
        let level: Int
        let owner: String
        let restoring: Bool
    }

    private struct Gate: Hashable {
        let pending: Int?
        let paused: Bool
    }

    private var snapshot: Snapshot? {
        profiles.first.map { Snapshot(level: $0.level, owner: $0.ownerId, restoring: sync?.isRestoring == true) }
    }

    func body(content: Content) -> some View {
        content
            .onChange(of: snapshot, initial: true) { old, new in
                guard let new else { return }
                let level = CelebratedLevels().observe(level: new.level, owner: new.owner, restoring: new.restoring,
                                                       justRestored: old?.restoring == true)
                if let level { pending = max(pending ?? 0, level) }
            }
            // Un attimo di respiro: prima la missione (o la chiusura della fotocamera), poi il livello.
            .task(id: Gate(pending: pending, paused: paused)) {
                guard let level = pending, !paused, shown == nil else { return }
                try? await Task.sleep(for: .milliseconds(1100))
                guard !Task.isCancelled else { return }
                // Senza la salita della copertina: la sequenza la fa la vista.
                withTransaction(Self.instant) {
                    shown = level
                    pending = nil
                }
            }
            .fullScreenCover(isPresented: presented) {
                if let shown {
                    LevelUpCelebration(level: shown, xpToNext: xpToNext(shown)) {
                        withTransaction(Self.instant) { self.shown = nil }
                    }
                    .presentationBackground(.clear)
                }
            }
            #if DEBUG
            // `-celebrateLevel N`: prova sul telefono senza salire davvero (non tocca il livello salvato).
            .task {
                let level = UserDefaults.standard.integer(forKey: "celebrateLevel")
                if level > 0 { pending = level }
            }
            #endif
    }

    private static var instant: Transaction {
        var t = Transaction()
        t.disablesAnimations = true
        return t
    }

    private var presented: Binding<Bool> {
        Binding(get: { shown != nil }, set: { if !$0 { shown = nil } })
    }

    private func xpToNext(_ level: Int) -> Int? {
        guard let xp = profiles.first?.xp, LevelSystem.level(forXP: xp) == level else { return nil }
        return LevelSystem.xpToReach(level + 1) - xp
    }
}
