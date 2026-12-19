import SwiftUI
import UIKit

/// Filtro di rarità sopra la mappa (tab Mappa): un pulsante di vetro neutro che dice cosa si
/// vede e apre il menu nativo. Vale per i propri spot e per la Community. Sulla mappa niente
/// accento: il colore della rarità solo sul pallino.
struct MapRarityMenu: View {
    @Binding var rarity: Rarity?

    var body: some View {
        Menu {
            Picker("Rarità", selection: $rarity) {
                Text("Tutte le rarità").tag(Rarity?.none)
                ForEach(Rarity.allCases) { item in
                    Label { Text(item.displayName) } icon: { Self.menuDot(item.color) }
                        .tag(Optional(item))
                }
            }
            .pickerStyle(.inline)
        } label: {
            HStack(spacing: CSSpace.xs) {
                if let rarity {
                    Circle().fill(rarity.color)
                        .frame(width: CSSize.statusDot, height: CSSize.statusDot)
                    Text(rarity.displayName)
                } else {
                    Image(systemName: "line.3.horizontal.decrease")
                    Text("Tutte le rarità")
                }
                Image(systemName: "chevron.down")
                    .font(CSFont.caption(11).weight(.bold))
                    .foregroundStyle(CSColor.inkSecondary)
            }
            .font(CSFont.caption(14).weight(.semibold))
            .foregroundStyle(CSColor.ink)
            .lineLimit(1)
            .padding(.horizontal, CSSpace.md)
            .frame(minHeight: CSSize.minTap)
            .glassEffect(.regular.interactive(), in: .capsule)
            .contentShape(.capsule)
        }
        .sensoryFeedback(.selection, trigger: rarity)
        .accessibilityLabel("Filtro rarità")
        .accessibilityValue(rarity.map { Text($0.displayName) } ?? Text("Tutte le rarità"))
    }

    /// Nei menu di sistema le icone diventano monocrome: il pallino colorato va reso "originale".
    private static func menuDot(_ color: Color) -> Image {
        let dot = UIImage(systemName: "circle.fill")?
            .withTintColor(UIColor(color), renderingMode: .alwaysOriginal)
        return dot.map(Image.init(uiImage:)) ?? Image(systemName: "circle.fill")
    }
}
