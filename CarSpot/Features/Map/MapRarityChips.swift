import SwiftUI

/// Filtro di rarità sopra la mappa (tab Mappa): chip di vetro in una riga che scorre, a sinistra
/// del pulsante posizione. Vale per i propri spot e per la Community. Scelto = pieno come i chip
/// del Garage (accento, o il colore della rarità con testo scuro).
struct MapRarityChips: View {
    @Binding var rarity: Rarity?

    var body: some View {
        ScrollView(.horizontal) {
            GlassEffectContainer(spacing: CSSpace.xs) {
                HStack(spacing: CSSpace.xs) {
                    chip(Text("Tutte"), dot: nil, fill: CSColor.accent, onFill: CSColor.inkInverse,
                         selected: rarity == nil) { rarity = nil }
                        .accessibilityLabel("Tutte le rarità")
                    ForEach(Rarity.allCases) { item in
                        chip(Text(item.localizedName), dot: item.color, fill: item.color, onFill: CSColor.inkOnBright,
                             selected: rarity == item) { rarity = rarity == item ? nil : item }
                    }
                }
                .padding(.horizontal, CSSpace.lg)
            }
        }
        .scrollIndicators(.hidden)
        .sensoryFeedback(.selection, trigger: rarity)
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Filtro rarità")
    }

    private func chip(_ title: Text, dot: Color?, fill: Color, onFill: Color, selected: Bool,
                      action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: CSSpace.xs) {
                if let dot, !selected {
                    Circle().fill(dot).frame(width: CSSize.statusDot, height: CSSize.statusDot)
                }
                title
            }
            .font(CSFont.caption(13).weight(.semibold))
            .foregroundStyle(selected ? onFill : CSColor.ink)
            .lineLimit(1)
            .fixedSize()
            .padding(.horizontal, CSSpace.md)
            .frame(minHeight: CSSize.minTap)
            .background { if selected { Capsule().fill(fill) } }
            .glassEffect(selected ? .identity : .regular.interactive(), in: .capsule)
            .contentShape(.capsule)
        }
        .buttonStyle(CSPressStyle())
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}
