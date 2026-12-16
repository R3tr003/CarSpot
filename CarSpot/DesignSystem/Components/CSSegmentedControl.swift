import SwiftUI

/// Selettore a segmenti di CarSpot, al posto del segmentato di sistema: binario `nested`,
/// pillola accent che scivola sotto la voce scelta (come i chip selezionati). Con Dynamic
/// Type da accessibilità le voci vanno in colonna. L'haptic lo mette chi lo usa.
struct CSSegmentedControl<Value: Hashable>: View {
    let title: LocalizedStringKey
    @Binding var selection: Value
    let options: [Value]
    let label: (Value) -> Text

    @Namespace private var thumb
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.dynamicTypeSize) private var typeSize

    init(_ title: LocalizedStringKey, selection: Binding<Value>, options: [Value],
         label: @escaping (Value) -> Text) {
        self.title = title
        _selection = selection
        self.options = options
        self.label = label
    }

    /// Capsula in riga; in colonna (Dynamic Type grande) angoli arrotondati.
    private var shape: AnyShape {
        typeSize.isAccessibilitySize
            ? AnyShape(RoundedRectangle(cornerRadius: CSRadius.sm, style: .continuous))
            : AnyShape(Capsule())
    }

    var body: some View {
        let layout = typeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(spacing: CSSpace.xxs))
            : AnyLayout(HStackLayout(spacing: CSSpace.xxs))
        layout {
            ForEach(options, id: \.self) { option in
                segment(option, selected: option == selection)
            }
        }
        .padding(CSSpace.xxs)
        .background(shape.fill(CSColor.nested))
        // Si anima solo la pillola: il contenuto che cambia sotto resta senza animazione.
        .animation(reduceMotion ? nil : .snappy(duration: 0.28), value: selection)
        .accessibilityElement(children: .contain)
        .accessibilityLabel(title)
    }

    private func segment(_ option: Value, selected: Bool) -> some View {
        Button {
            if !selected { selection = option }
        } label: {
            label(option)
                .font(CSFont.title(15))
                .foregroundStyle(selected ? CSColor.inkInverse : CSColor.inkSecondary)
                .lineLimit(1)
                .minimumScaleFactor(0.8)
                .padding(.horizontal, CSSpace.sm)
                .frame(maxWidth: .infinity, minHeight: CSSize.minTap)
                .background {
                    if selected {
                        shape.fill(CSColor.accent)
                            .matchedGeometryEffect(id: "thumb", in: thumb)
                    }
                }
                .contentShape(shape)
        }
        .buttonStyle(CSPressStyle())
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}
