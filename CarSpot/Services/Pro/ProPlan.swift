import Foundation
import RevenueCat

/// Un piano di CarSpot Pro come lo mostra il paywall. I prezzi arrivano sempre dallo store.
struct ProPlan: Identifiable {
    let product: StoreProduct
    /// Pacchetto RevenueCat: comprando questo, il ricavo resta legato all'offering. `nil` con StoreKit diretto.
    let package: Package?
    /// Prova gratuita, solo se l'utente ne ha ancora diritto (una per gruppo di abbonamenti).
    let trial: RevenueCat.SubscriptionPeriod?

    var id: String { product.productIdentifier }
    var isYearly: Bool { product.subscriptionPeriod?.unit == .year }

    /// "7 giorni", "1 mese": durata della prova nella lingua dell'app.
    var trialLength: String? {
        guard let trial else { return nil }
        let formatter = DateComponentsFormatter()
        var calendar = Calendar(identifier: .gregorian)
        calendar.locale = .app
        formatter.calendar = calendar
        formatter.unitsStyle = .full
        let components: DateComponents
        switch trial.unit {
        case .day: (components, formatter.allowedUnits) = (DateComponents(day: trial.value), .day)
        case .week: (components, formatter.allowedUnits) = (DateComponents(day: trial.value * 7), .day)
        case .month: (components, formatter.allowedUnits) = (DateComponents(month: trial.value), .month)
        case .year: (components, formatter.allowedUnits) = (DateComponents(year: trial.value), .year)
        @unknown default: return nil
        }
        return formatter.string(from: components)
    }

    /// Risparmio dell'annuale su 12 mesi pagati uno a uno, per difetto. `nil` se non conviene.
    static func savingsPercent(yearly: Decimal, monthly: Decimal) -> Int? {
        guard yearly > 0, monthly > 0 else { return nil }
        let saved = (1 - yearly / (monthly * 12)) * 100
        let percent = Int(NSDecimalNumber(decimal: saved).doubleValue.rounded(.down))
        return percent > 0 ? percent : nil
    }
}

/// Esito di un acquisto; il valore grezzo è quello di `purchase_result` nelle statistiche.
enum ProPurchaseResult: String {
    case purchased, cancelled, pending, failed, offline
    /// Acquisti vietati sul telefono (Tempo di utilizzo, profilo aziendale).
    case notAllowed = "not_allowed"
    /// L'Apple ID ha già l'abbonamento, magari legato a un altro utente CarSpot.
    case alreadyOwned = "already_owned"

    init(error: any Error) {
        self = switch error as? RevenueCat.ErrorCode {
        case .purchaseCancelledError: .cancelled
        // In attesa: "Chiedi di acquistare" o verifica della banca.
        case .paymentPendingError, .operationAlreadyInProgressForProductError: .pending
        case .networkError, .offlineConnectionError, .productRequestTimedOut: .offline
        case .purchaseNotAllowedError, .insufficientPermissionsError: .notAllowed
        case .productAlreadyPurchasedError, .receiptAlreadyInUseError, .receiptInUseByOtherSubscriberError,
             .purchaseBelongsToOtherUser: .alreadyOwned
        default: .failed
        }
    }
}
