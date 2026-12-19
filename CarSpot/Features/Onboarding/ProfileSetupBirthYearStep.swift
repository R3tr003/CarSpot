import SwiftUI

/// Anno di nascita. Resta sul telefono e decide annunci e Community. Si parte da nessun anno
/// (0): senza una scelta non si va avanti, così nessuno risulta adulto per caso.
struct ProfileSetupBirthYearStep: View {
    @Binding var year: Int

    var body: some View {
        ProfileSetupPage(
            title: "Quando sei nato?",
            subtitle: "Ci serve solo l'anno, per mostrarti annunci adatti e per la Community, che è dai 14 anni. Resta su questo iPhone."
        ) {
            Picker("Anno di nascita", selection: $year) {
                Text("Scegli l'anno")
                    .font(CSFont.title(20))
                    .foregroundStyle(CSColor.inkTertiary)
                    .tag(0)
                ForEach(AgeGate.selectableYears(), id: \.self) { value in
                    Text(verbatim: String(value))
                        .font(CSFont.title(20))
                        .foregroundStyle(CSColor.ink)
                        .tag(value)
                }
            }
            .pickerStyle(.wheel)
            .frame(maxWidth: 240)
        }
    }
}
