import SwiftUI
import UIKit

/// Sfondo con la foto anonimizzata: stessi valori in `CaptureView` e nel volo, così il volo
/// parte esattamente da ciò che si vede.
enum PhotoBackdrop {
    static let blur: CGFloat = 6
    static let dim = 0.7
}

/// Il momento dopo il salvataggio: sopra la foto sfocata (lo sfondo di `CaptureView`) sale la
/// carta con l'immagine del catalogo del modello (la foto scattata resta in "Il tuo scatto"),
/// la rarità si legge dal materiale, una sola vibrazione all'arrivo. Si inclina col dito
/// (resistenza elastica oltre ~16°) e, su device, col giroscopio.
///
/// Sequenza (ms dall'apparizione): 120 la carta sale (molla senza rimbalzo, 560) · 680
/// arrivo + vibrazione (+ auto‑inclinazione da Rara in su) · 770 pila dei doppioni ·
/// 880 nota nuova/doppione · 1040 ricompensa e azioni · 1290 avanza la barra del livello.
/// Tocco sullo sfondo = stato finale. Riduci movimento: solo dissolvenze, niente salita né
/// inclinazione (la vibrazione resta).
struct CardRevealView: View {
    let card: SpotCard
    /// Non più usata: la foto resta nello sfondo di `CaptureView`, la carta mostra il catalogo.
    let photo: UIImage?
    let info: RevealInfo
    var onAnother: () -> Void
    var onDone: () -> Void

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.accessibilityVoiceOverEnabled) private var voiceOver
    @Environment(\.dynamicTypeSize) private var typeSize

    @State private var rise = 0.0             // 0 = carta più in basso e piccola, 1 = al suo posto
    @State private var cardShown = false
    @State private var cardSettled = false     // scala 0,97 → 1
    @State private var ghostsShown = false
    @State private var noteShown = false
    @State private var footerShown = false
    @State private var barFraction: Double
    @State private var landed = 0              // trigger della vibrazione unica
    @State private var skipped = false
    @State private var tilt = CardTilt()
    @State private var motion = MotionManager()
    @State private var pitchBase: Double?
    /// Altezza reale di nota + ricompensa + bottoni (misurata): la carta prende lo spazio che resta.
    @State private var bottomHeight: CGFloat = 230
    /// Per le statistiche: quanto resta a schermo il reveal e se viene saltato.
    @State private var shownAt = Date.now
    /// Modello del catalogo sulla carta, calcolato una volta (il `body` gira a 60 Hz col giroscopio).
    @State private var catalog: CardCatalogInfo?

    init(card: SpotCard, photo: UIImage?, info: RevealInfo,
         onAnother: @escaping () -> Void, onDone: @escaping () -> Void) {
        self.card = card
        self.photo = photo
        self.info = info
        self.onAnother = onAnother
        self.onDone = onDone
        // Se sale di livello la barra riparte da zero e arriva al punto raggiunto.
        _barFraction = State(initialValue: info.levelAfter > info.levelBefore ? 0 : info.fractionBefore)
        _catalog = State(initialValue: CatalogStore.shared.matcher.flatMap {
            CardCatalogInfo.resolve(make: card.make, model: card.model, year: card.year, matcher: $0)
        })
    }

    // MARK: Costanti di motion

    /// Curva "out" dei testi (cubic-bezier 0,22 · 1 · 0,36 · 1 del prototipo).
    private static func out(_ duration: Double) -> Animation {
        .timingCurve(0.22, 1, 0.36, 1, duration: duration)
    }
    private static let riseSpring = Animation.spring(duration: 0.56, bounce: 0)
    /// Inclinazione automatica all'atterraggio, in gradi, solo da Rara in su.
    private var autoTilt: Double {
        guard !info.isRepeat else { return 0 }
        switch card.rarity {
        case .comune: return 0
        case .rara: return 7
        case .epica: return 8
        case .leggendaria: return 9
        }
    }

    /// Una sola vibrazione, più forte quanto più è rara. Una ripetizione resta leggera.
    private var landingFeedback: SensoryFeedback {
        if info.isRepeat { return .impact(weight: .light, intensity: 0.4) }
        switch card.rarity {
        case .comune: return .impact(weight: .light, intensity: 0.6)
        case .rara: return .impact(weight: .medium, intensity: 0.8)
        case .epica: return .impact(weight: .heavy, intensity: 0.85)
        case .leggendaria: return .impact(weight: .heavy, intensity: 1)
        }
    }

    // MARK: Body

    var body: some View {
        GeometryReader { geo in
            let m = Metrics(size: geo.size, insets: geo.safeAreaInsets, bottomHeight: bottomHeight)
            ZStack(alignment: .top) {
                Color.clear
                stage(m)
                    .position(x: m.cardRect.midX, y: m.cardRect.midY)
                VStack(spacing: CSSpace.lg) {
                    note
                    footer
                }
                .padding(.horizontal, CSSpace.lg)
                .padding(.bottom, m.bottomPad)
                .onGeometryChange(for: CGFloat.self) { $0.size.height.rounded(.up) } action: { bottomHeight = $0 }
                .frame(maxHeight: .infinity, alignment: .bottom)
            }
            .frame(width: geo.size.width, height: geo.size.height)
            .contentShape(Rectangle())
            .onTapGesture { skip() }
        }
        .ignoresSafeArea()
        .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
        .sensoryFeedback(landingFeedback, trigger: landed)
        .task(id: skipped) {
            if skipped || voiceOver { finish() } else { await play() }
        }
        // Un solo handler: roll e pitch cambiano insieme a ogni campione (60 Hz).
        .onChange(of: [motion.roll, motion.pitch]) { _, _ in applyGyro() }
        .onDisappear {
            tilt.stop()
            motion.stop()
            AppServices.analytics.track(.revealViewed(
                rarity: String(describing: card.rarity), skipped: skipped,
                watchedMs: Int(Date.now.timeIntervalSince(shownAt) * 1000), isRepeat: info.isRepeat,
                copyNumber: info.copyNumber, isNewMake: info.isNewMake))
        }
    }

    // MARK: Carta

    private func stage(_ m: Metrics) -> some View {
        ZStack {
            if info.isDuplicate {
                ghost(m, index: 2)
                ghost(m, index: 1)
            }
            // Carta piccola (schermi bassi): meno dati, immagine più grande.
            SpotCardView(card: card, catalog: catalog,
                         roll: max(-1, min(1, tilt.x / CardTilt.limit)),
                         pitch: max(-1, min(1, tilt.y / CardTilt.limit)),
                         density: m.cardRect.width < 220 ? .medium : .full,
                         copies: info.isRepeat ? 1 : info.copyNumber)
                .frame(width: m.cardRect.width, height: m.cardRect.height)
        }
        .frame(width: m.cardRect.width, height: m.cardRect.height)
        .scaleEffect(reduceMotion ? 1 : (cardSettled ? 1 : 0.97) * (0.86 + 0.14 * rise))
        .offset(y: reduceMotion ? 0 : (1 - rise) * 60)
        .opacity(cardShown ? 1 : 0)
        .rotation3DEffect(.degrees(tilt.x), axis: (x: 0, y: 1, z: 0), perspective: 0.55)
        .rotation3DEffect(.degrees(tilt.y), axis: (x: 1, y: 0, z: 0), perspective: 0.55)
        .gesture(
            DragGesture(minimumDistance: 2)
                .onChanged { value in
                    guard !reduceMotion else { return }
                    tilt.drag(translation: value.translation)
                }
                .onEnded { value in
                    guard !reduceMotion else { return }
                    tilt.release(velocity: value.velocity)
                }
        )
    }

    /// Una delle due carte "della pila" dietro la carta nuova di un doppione.
    private func ghost(_ m: Metrics, index: Int) -> some View {
        let shape = RoundedRectangle(cornerRadius: CSRadius.card, style: .continuous)
        let step = CGFloat(index)
        return shape
            // Stesso fondo pastello della carta: la pila sembra di carte vere.
            .fill(card.rarity.cardSurface)
            .overlay { shape.strokeBorder(card.rarity.color.opacity(0.6), lineWidth: 1) }
            .frame(width: m.cardRect.width, height: m.cardRect.height)
            .opacity(ghostsShown ? (index == 1 ? 1 : 0.7) : 0)
            // Con Riduci movimento la posizione finale è fissa e cambia solo l'opacità.
            .offset(x: ghostsShown || reduceMotion ? 9 * step : 0,
                    y: ghostsShown || reduceMotion ? -9 * step : 0)
            .rotationEffect(.degrees(ghostsShown || reduceMotion ? 2 * Double(index) : 0))
            .accessibilityHidden(true)
    }

    // MARK: Nota, ricompensa, azioni

    private var noteLines: (title: String, detail: String) {
        if info.isRepeat {
            return (String(localized: "Già vista qui"),
                    String(localized: "Questa auto l'hai già catturata: nessun punto"))
        }
        if info.isDuplicate {
            return (String(localized: "La tua \(info.copyNumber)ª \(card.model)"),
                    String(localized: "Aggiunta alla pila · \(info.copyNumber) copie"))
        }
        // Sulla primissima carta "prima <Marca>" sarebbe solo un doppione della frase.
        let detail = info.isNewMake && info.cardNumber > 1
            ? String(localized: "Carta \(info.cardNumber) · prima \(card.make)")
            : String(localized: "Carta \(info.cardNumber)")
        return (String(localized: "Nuova nella collezione"), detail)
    }

    private var note: some View {
        let lines = noteLines
        return VStack(spacing: 3) {
            Text(verbatim: lines.title)
                .font(CSFont.title(17))
                .foregroundStyle(info.isRepeat ? CSColor.inkSecondary : CSColor.ink)
                .lineLimit(2).minimumScaleFactor(0.8)
            Text(verbatim: lines.detail)
                .font(CSFont.caption(13))
                .foregroundStyle(CSColor.inkSecondary)
                .monospacedDigit()
                .lineLimit(2).minimumScaleFactor(0.8)
        }
        .multilineTextAlignment(.center)
        .accessibilityElement(children: .combine)
        .opacity(noteShown ? 1 : 0)
        .offset(y: noteShown || reduceMotion ? 0 : 10)
    }

    private var footer: some View {
        VStack(spacing: CSSpace.md) {
            if !info.isRepeat { reward }
            let layout = typeSize >= .xLarge
                ? AnyLayout(VStackLayout(spacing: CSSpace.sm))
                : AnyLayout(HStackLayout(spacing: CSSpace.sm))
            layout {
                GhostButton(title: "Cattura un'altra", action: onAnother)
                PrimaryButton(title: "Fatto", haptic: false, action: onDone)
            }
        }
        .opacity(footerShown ? 1 : 0)
        .offset(y: footerShown || reduceMotion ? 0 : 10)
        .allowsHitTesting(footerShown)
    }

    /// "+N XP" statico (niente conteggio) e la barra del livello, che avanza una volta.
    private var reward: some View {
        VStack(spacing: CSSpace.sm) {
            HStack {
                if info.xpGained > 0 {
                    Text("+\(info.xpGained) PE")
                        .font(CSFont.numeric(15))
                        .foregroundStyle(CSColor.accent)
                } else {
                    Text("Nessun punto per questa copia")
                        .font(CSFont.caption(13))
                        .foregroundStyle(CSColor.inkSecondary)
                }
                Spacer(minLength: CSSpace.sm)
                Text("Livello \(info.levelAfter) · \(info.xpInLevel) / \(info.xpForLevel) PE")
                    .font(CSFont.caption(13))
                    .monospacedDigit()
                    .foregroundStyle(CSColor.inkSecondary)
            }
            Capsule()
                .fill(CSColor.nested)
                .frame(height: 4)
                .overlay(alignment: .leading) {
                    GeometryReader { track in
                        Capsule().fill(CSColor.accent)
                            .frame(width: track.size.width * max(0, min(1, barFraction)))
                    }
                }
                .accessibilityHidden(true)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(info.xpGained > 0
            ? String(localized: "Più \(info.xpGained) punti esperienza")
            : String(localized: "Nessun punto per questa copia"))
        .accessibilityValue("Livello \(info.levelAfter), \(info.xpInLevel) su \(info.xpForLevel)")
    }

    // MARK: Sequenza

    private func skip() {
        guard !skipped else { return }
        skipped = true
    }

    private func play() async {
        let clock = ContinuousClock()
        let start = clock.now
        func wait(_ ms: Int) async -> Bool {
            do { try await clock.sleep(until: start.advanced(by: .milliseconds(ms))) } catch { return false }
            return true
        }

        if reduceMotion {
            // Solo dissolvenze: la carta compare già al suo posto.
            withAnimation(.easeOut(duration: 0.25)) {
                rise = 1; cardShown = true; cardSettled = true
            }
            guard await wait(250) else { return }
            landed += 1
            if info.isDuplicate { withAnimation(.easeOut(duration: 0.2)) { ghostsShown = true } }
            guard await wait(450) else { return }
            withAnimation(.easeOut(duration: 0.25)) { noteShown = true }
            guard await wait(600) else { return }
            withAnimation(.easeOut(duration: 0.25)) { footerShown = true }
            guard await wait(750) else { return }
            withAnimation(.easeOut(duration: 0.4)) { barFraction = info.fractionAfter }
            return
        }

        // 1. La carta sale dal basso sopra la foto sfocata e si posa.
        guard await wait(120) else { return }
        withAnimation(Self.riseSpring) { rise = 1; cardSettled = true }
        withAnimation(.easeOut(duration: 0.22)) { cardShown = true }

        // 2. Arrivo: vibrazione unica, la carta prende luce.
        guard await wait(680) else { return }
        landed += 1
        if autoTilt > 0 { tilt.setAuto(x: autoTilt, y: -autoTilt * 0.45) }

        if info.isDuplicate {
            guard await wait(770) else { return }
            withAnimation(Self.out(0.45)) { ghostsShown = true }
        }

        // 3. Nota nuova/doppione, poi ricompensa e azioni.
        guard await wait(880) else { return }
        withAnimation(Self.out(0.38)) { noteShown = true }
        guard await wait(1040) else { return }
        withAnimation(Self.out(0.38)) { footerShown = true }
        guard await wait(1060) else { return }
        tilt.setAuto(x: 0, y: 0)
        guard await wait(1290) else { return }
        withAnimation(Self.out(0.8)) { barFraction = info.fractionAfter }

        guard await wait(1500) else { return }
        enableGyro()
    }

    /// Stato finale subito (tocco sullo sfondo, VoiceOver).
    private func finish() {
        if landed == 0 { landed += 1 }   // la vibrazione unica c'è comunque
        withAnimation(.easeOut(duration: 0.15)) {
            rise = 1; cardShown = true; cardSettled = true
            ghostsShown = info.isDuplicate; noteShown = true; footerShown = true
            barFraction = info.fractionAfter
        }
        tilt.setAuto(x: 0, y: 0)
        enableGyro()
    }

    // MARK: Giroscopio

    private func enableGyro() {
        guard !reduceMotion, pitchBase == nil else { return }
        motion.start()
        pitchBase = motion.pitch
        applyGyro()
    }

    private func applyGyro() {
        guard let base = pitchBase, !reduceMotion else { return }
        // Come il dettaglio carta: ±8° a fondo scala. Il beccheggio è relativo a come si tiene il telefono.
        let pitch = max(-1, min(1, motion.pitch - base))
        tilt.setGyro(x: motion.roll * 8, y: -pitch * 8)
    }
}

// MARK: - Geometria

/// Misure del layout. La carta occupa lo spazio tra la barra in alto e il blocco in basso (nota,
/// ricompensa, bottoni), la cui altezza è misurata: i bottoni restano sempre raggiungibili.
private struct Metrics {
    static let cardAspect: CGFloat = 0.7          // come SpotCardView

    let bottomPad: CGFloat
    let cardRect: CGRect

    init(size: CGSize, insets: EdgeInsets, bottomHeight: CGFloat) {
        // Sotto la barra in alto (titolo + X) della cattura.
        let top = insets.top + CSSpace.lg + CSSize.minTap + CSSpace.md
        bottomPad = max(insets.bottom, CSSpace.md) + CSSpace.sm
        let available = max(0, size.height - top - bottomHeight - CSSpace.lg)
        let width = max(140, min(260, size.width - 120, available * Self.cardAspect))
        let height = width / Self.cardAspect
        // Centrata nello spazio libero (mai sotto la barra in alto).
        let y = top + max(0, (available - height) / 2)
        cardRect = CGRect(x: (size.width - width) / 2, y: y, width: width, height: height)
    }
}

// MARK: - Inclinazione

/// Inclinazione della carta come molla critica guidata dal display: segue il dito 1:1 con
/// resistenza elastica oltre `limit` gradi, al rilascio torna a riposo ereditando la velocità.
/// L'inclinazione automatica e quella del giroscopio spostano il punto di riposo.
@MainActor
@Observable
private final class CardTilt {
    /// Gradi oltre i quali il dito incontra resistenza.
    static let limit = 16.0
    /// Pixel di trascinamento per grado.
    private static let pointsPerDegree = 6.0
    private static let stiffness = 170.0

    /// Rotazione attorno a Y e a X, in gradi.
    private(set) var x = 0.0
    private(set) var y = 0.0

    @ObservationIgnored private var vx = 0.0
    @ObservationIgnored private var vy = 0.0
    @ObservationIgnored private var autoX = 0.0
    @ObservationIgnored private var autoY = 0.0
    @ObservationIgnored private var gyroX = 0.0
    @ObservationIgnored private var gyroY = 0.0
    @ObservationIgnored private var dragging = false
    @ObservationIgnored private var startX = 0.0
    @ObservationIgnored private var startY = 0.0
    @ObservationIgnored private var lastTick = 0.0
    @ObservationIgnored private var link: CADisplayLink?

    // Dito

    func drag(translation: CGSize) {
        if !dragging {
            dragging = true
            startX = x
            startY = y
            vx = 0
            vy = 0
        }
        x = Self.resist(startX + translation.width / Self.pointsPerDegree)
        y = Self.resist(startY - translation.height / Self.pointsPerDegree)
    }

    func release(velocity: CGSize) {
        guard dragging else { return }
        dragging = false
        // Velocità del dito in gradi/s, attenuata dalla resistenza (derivata della tangente iperbolica).
        let ex = 1 - pow(x / Self.limit, 2)
        let ey = 1 - pow(y / Self.limit, 2)
        vx = max(-400, min(400, velocity.width / Self.pointsPerDegree * ex))
        vy = max(-400, min(400, -velocity.height / Self.pointsPerDegree * ey))
        wake()
    }

    // Punto di riposo

    func setAuto(x: Double, y: Double) {
        autoX = x
        autoY = y
        wake()
    }

    func setGyro(x: Double, y: Double) {
        gyroX = x
        gyroY = y
        wake()
    }

    func stop() {
        link?.invalidate()
        link = nil
    }

    // Molla

    private static func resist(_ value: Double) -> Double {
        limit * tanh(value / limit)
    }

    private func wake() {
        if link == nil {
            let proxy = DisplayLinkProxy()
            proxy.owner = self
            let newLink = CADisplayLink(target: proxy, selector: #selector(DisplayLinkProxy.tick(_:)))
            newLink.add(to: .main, forMode: .common)
            link = newLink
        }
        lastTick = CACurrentMediaTime()
        link?.isPaused = false
    }

    fileprivate func step(_ link: CADisplayLink) {
        let dt = min(max(link.timestamp - lastTick, 0), 1.0 / 30)
        lastTick = link.timestamp
        guard !dragging else { return }
        let k = Self.stiffness
        let c = 2 * k.squareRoot()          // smorzamento critico: niente rimbalzo
        let goalX = autoX + gyroX
        let goalY = autoY + gyroY
        vx += (-k * (x - goalX) - c * vx) * dt
        vy += (-k * (y - goalY) - c * vy) * dt
        x += vx * dt
        y += vy * dt
        let settled = abs(x - goalX) < 0.01 && abs(y - goalY) < 0.01 && abs(vx) < 0.05 && abs(vy) < 0.05
        if settled {
            x = goalX
            y = goalY
            vx = 0
            vy = 0
            link.isPaused = true
        }
    }
}

/// Il display link trattiene il suo target: questo ponte tiene solo un riferimento debole.
@MainActor
private final class DisplayLinkProxy: NSObject {
    weak var owner: CardTilt?

    @objc func tick(_ link: CADisplayLink) {
        guard let owner else {
            link.invalidate()
            return
        }
        owner.step(link)
    }
}

#Preview {
    ZStack {
        CSColor.base.ignoresSafeArea()
        CardRevealView(
            card: SpotCard.sample[1], photo: nil,
            info: RevealInfo(isRepeat: false, copyNumber: 3, cardNumber: 13, isNewMake: false,
                             xpGained: 32, levelBefore: 1, levelAfter: 1,
                             fractionBefore: 0.18, fractionAfter: 0.5, xpInLevel: 50, xpForLevel: 100),
            onAnother: {}, onDone: {})
    }
    .preferredColorScheme(.dark)
}
