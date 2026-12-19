import Testing
import Foundation
import RevenueCat
@testable import CarSpot

struct ProPlanTests {
    @Test func savingsAreRoundedDown() {
        // 19,99 € contro 35,88 €: 44,28 %.
        #expect(ProPlan.savingsPercent(yearly: Decimal(string: "19.99")!, monthly: Decimal(string: "2.99")!) == 44)
    }

    @Test func noSavingsNoBadge() {
        #expect(ProPlan.savingsPercent(yearly: 36, monthly: 3) == nil)
        #expect(ProPlan.savingsPercent(yearly: 40, monthly: 3) == nil)
        #expect(ProPlan.savingsPercent(yearly: 20, monthly: 0) == nil)
    }

    @Test func purchaseErrorsMapToTheRightOutcome() {
        // Come NSError: è così che l'SDK li lancia.
        func outcome(_ code: ErrorCode) -> ProPurchaseResult { ProPurchaseResult(error: code as NSError) }
        #expect(outcome(.purchaseCancelledError) == .cancelled)
        #expect(outcome(.paymentPendingError) == .pending)
        #expect(outcome(.offlineConnectionError) == .offline)
        #expect(outcome(.purchaseNotAllowedError) == .notAllowed)
        #expect(outcome(.receiptInUseByOtherSubscriberError) == .alreadyOwned)
        #expect(outcome(.storeProblemError) == .failed)
        #expect(ProPurchaseResult(error: CancellationError()) == .failed)
    }
}
