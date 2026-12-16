import SwiftUI

/// Header used at the top of each sheet screen: big title on the left, an optional
/// share button and the user avatar on the right (Flighty-style banner).
/// L'avatar apre un menu nativo (vetro di sistema): profilo e impostazioni, via le
/// azioni d'ambiente `openProfile` / `openSettings`.
struct SheetHeader: View {
    let title: LocalizedStringKey
    /// Il bottone Condividi compare solo se l'azione è fornita.
    var onShare: (() -> Void)? = nil

    @Environment(\.openProfile) private var openProfile
    @Environment(\.openSettings) private var openSettings
    @Environment(ProfileAccount.self) private var account: ProfileAccount?

    var body: some View {
        HStack(alignment: .center) {
            Text(title)
                .font(CSFont.display(34))
                .foregroundStyle(CSColor.ink)
                .lineLimit(1)
                .minimumScaleFactor(0.7)
                .accessibilityAddTraits(.isHeader)
            Spacer()
            if let onShare {
                Button(action: onShare) {
                    Image(systemName: "square.and.arrow.up")
                        .font(CSFont.title(17))
                        .foregroundStyle(CSColor.ink)
                        .frame(width: CSSize.minTap, height: CSSize.minTap)
                        .glassEffect(.regular, in: .circle)
                        .contentShape(.circle)
                }
                .buttonStyle(CSPressStyle())
                .accessibilityLabel("Condividi")
            }
            Menu {
                // Titolo + sottotitolo come in Flighty ("Andrea / Modifica profilo").
                Button { openProfile() } label: {
                    Text(menuName)
                    Text("Modifica profilo")
                    Image(systemName: "person.crop.circle.fill")
                }
                Button { openSettings() } label: {
                    Label("Impostazioni", systemImage: "gearshape")
                }
            } label: {
                UserAvatar(size: 50, name: account?.username ?? "", avatar: account?.avatar)
                    .frame(minWidth: CSSize.minTap, minHeight: CSSize.minTap)
                    .contentShape(.circle)
            }
            .accessibilityLabel("Profilo")
            .accessibilityHint("Apre profilo e impostazioni")
        }
    }

    /// Nome e cognome se ci sono, altrimenti il nome da spotter.
    private var menuName: String {
        if let full = AppServices.auth.personName?.fullName, !full.isEmpty { return full }
        if let name = account?.username, !name.isEmpty { return "@\(name)" }
        return String(localized: "Spotter")
    }
}

/// Azione d'ambiente avvolta in un tipo (come `DismissAction`): una closure nuda in
/// `@Entry` invaliderebbe le view che la leggono a ogni aggiornamento.
struct AccountAction {
    private let action: @MainActor () -> Void

    init(_ action: @escaping @MainActor () -> Void = {}) { self.action = action }

    @MainActor func callAsFunction() { action() }
}

/// Environment action to present the profile (triggered by the header avatar).
extension EnvironmentValues {
    @Entry var openProfile = AccountAction()
    @Entry var openSettings = AccountAction()
}

/// Avatar circolare: la foto profilo se c'è (`avatar`), altrimenti l'iniziale del nome su
/// accent pieno, senza alone (i colori di rarità sono riservati alle carte); senza nome
/// mostra un glifo persona.
struct UserAvatar: View {
    var size: CGFloat = 44
    var name: String = ""
    var avatar: AvatarRef? = nil

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var image: UIImage?

    private var initial: String? {
        name.first.map { String($0).uppercased() }
    }

    var body: some View {
        ZStack {
            Circle().fill(CSColor.accent)
            if let image {
                Image(uiImage: image)
                    .resizable()
                    .scaledToFill()
                    .frame(width: size, height: size)
                    .clipShape(Circle())
                    .transition(.opacity)
            } else if let initial {
                Text(initial)
                    .font(.system(size: size * 0.42, weight: .semibold))
                    .foregroundStyle(CSColor.inkInverse)
            } else {
                Image(systemName: "person.fill")
                    .font(.system(size: size * 0.42, weight: .bold))
                    .foregroundStyle(CSColor.inkInverse)
            }
        }
        .frame(width: size, height: size)
        .overlay { if AppServices.pro.isPro { proBadge } }
        .animation(reduceMotion ? nil : .easeOut(duration: 0.2), value: image == nil)
        .task(id: avatar) {
            guard let avatar else {
                image = nil
                return
            }
            image = await AvatarCache.shared.image(for: avatar)
        }
        .accessibilityHidden(true)
    }

    /// CarSpot Pro: anello oro fuori dal cerchio e stellina in basso a destra. Fuori dal frame,
    /// così l'avatar non cambia misura nei layout.
    private var proBadge: some View {
        let ring = max(2, size * 0.05)
        let star = max(16, size * 0.34)
        return ZStack(alignment: .bottomTrailing) {
            Circle()
                .strokeBorder(CSColor.pro, lineWidth: ring)
                .padding(-(ring + max(1.5, size * 0.03)))
            Image(systemName: "star.fill")
                .font(.system(size: star * 0.55, weight: .bold))
                .foregroundStyle(CSColor.inkOnBright)
                .frame(width: star, height: star)
                .background(Circle().fill(CSColor.pro))
                .overlay(Circle().strokeBorder(CSColor.base, lineWidth: max(1.5, star * 0.1)))
                .offset(x: star * 0.12, y: star * 0.12)
        }
        .allowsHitTesting(false)
    }
}

#Preview {
    ZStack {
        AsphaltBackground()
        VStack {
            SheetHeader(title: "Collezione")
            SheetHeader(title: "Oggi", onShare: {})
            UserAvatar(size: 88, name: "andre")
        }.padding()
    }
}
