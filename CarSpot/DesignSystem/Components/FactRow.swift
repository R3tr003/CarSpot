import SwiftUI

/// Riga etichetta/valore di un `Surface(.group)`. Con Dynamic Type molto grande etichetta e
/// valore vanno in colonna. VoiceOver legge `spoken` (unità per esteso: "4,2 secondi").
struct FactRow<Value: View>: View {
    private let label: LocalizedStringKey
    private let spoken: String
    private let value: Value

    init(_ label: LocalizedStringKey, spoken: String, @ViewBuilder value: () -> Value) {
        self.label = label
        self.spoken = spoken
        self.value = value()
    }

    var body: some View {
        ViewThatFits(in: .horizontal) {
            HStack(alignment: .firstTextBaseline) {
                labelText
                Spacer(minLength: CSSpace.md)
                value.multilineTextAlignment(.trailing)
            }
            VStack(alignment: .leading, spacing: CSSpace.xxs) {
                labelText
                value
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(label))
        .accessibilityValue(spoken)
    }

    private var labelText: some View {
        Text(label).font(CSFont.body(15)).foregroundStyle(CSColor.inkSecondary)
    }
}

extension FactRow where Value == Text {
    init(_ label: LocalizedStringKey, value: String, spoken: String? = nil) {
        self.init(label, spoken: spoken ?? value) {
            Text(value).font(CSFont.body(15)).monospacedDigit().foregroundStyle(CSColor.ink)
        }
    }
}

/// Etichetta piccola non interattiva ("Benzina", "Elettrica"): capsula annidata, testo neutro.
struct TagChip: View {
    let text: String

    var body: some View {
        Text(text)
            .font(CSFont.caption(13))
            .foregroundStyle(CSColor.ink)
            .padding(.horizontal, CSSpace.sm)
            .padding(.vertical, CSSpace.xxs)
            .background(CSColor.nested, in: Capsule())
    }
}

/// Più `TagChip` in fila; in colonna quando non ci stanno.
struct TagChips: View {
    let tags: [String]

    var body: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: CSSpace.xs) { chips }
            VStack(alignment: .leading, spacing: CSSpace.xs) { chips }
        }
    }

    private var chips: some View {
        ForEach(tags, id: \.self) { TagChip(text: $0) }
    }
}

#Preview {
    Surface(.group) {
        VStack(alignment: .leading, spacing: CSSpace.md) {
            FactRow("Peso", value: "1.360 kg", spoken: "1.360 chilogrammi")
            SurfaceDivider()
            FactRow("Alimentazione", spoken: "Benzina, Ibrida plug-in") {
                TagChips(tags: ["Benzina", "Ibrida plug-in"])
            }
        }
    }
    .padding()
    .background(CSColor.panel)
    .preferredColorScheme(.dark)
}
