import SwiftUI

/// Passo 2 · anno di nascita. Resta sul telefono e decide solo il trattamento degli annunci.
struct ProfileSetupBirthYearStep: View {
    @Binding var year: Int

    /// Anno proposto all'inizio: 18 anni fa (o il primo selezionabile se manca).
    static func defaultYear(now: Date = .now, calendar: Calendar = .current) -> Int {
        let target = calendar.component(.year, from: now) - AgeGate.adultAge
        let years = AgeGate.selectableYears(now: now, calendar: calendar)
        return years.contains(target) ? target : (years.first ?? target)
    }

    var body: some View {
        ProfileSetupPage(
            title: "Quando sei nato?",
            subtitle: "Ci serve solo l'anno, per mostrarti annunci adatti alla tua età. Resta su questo iPhone."
        ) {
            Picker("Anno di nascita", selection: $year) {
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
