import Foundation

/// L'anno sulla carta è la stima del riconoscimento oppure, se mancava, l'anno della cattura:
/// coincide con la cattura = non è un dato del modello e non va mostrato.
enum CaptureYear {
    static func estimate(_ year: Int, capturedAt: Date) -> Int? {
        year > 0 && year != Calendar.current.component(.year, from: capturedAt) ? year : nil
    }
}

extension SpotCard {
    /// Anno stimato dell'auto, se non è solo quello della cattura.
    var estimatedYear: Int? {
        CaptureYear.estimate(year, capturedAt: Calendar.current.date(byAdding: .day, value: -spottedDaysAgo, to: .now) ?? .now)
    }
}
