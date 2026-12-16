import Testing
import Foundation
@testable import CarSpot

struct AdPolicyTests {
    @Test func everySecondShot() {
        var policy = AdPolicy()
        #expect(policy.registerShot() == false)
        #expect(policy.nextShotHasAd)
        #expect(policy.registerShot() == true)
        #expect(policy.registerShot() == false)
        #expect(policy.registerShot() == true)
    }

    @Test func passSkipsTwoShots() {
        var policy = AdPolicy()
        _ = policy.registerShot()
        policy.grantPass()
        #expect(!policy.nextShotHasAd)
        #expect(policy.registerShot() == false)
        #expect(policy.registerShot() == false)
        // Finito il pass si riprende da dove si era.
        #expect(policy.registerShot() == true)
    }

    @Test func skippedAdStaysDue() {
        var policy = AdPolicy()
        _ = policy.registerShot()
        #expect(policy.registerShot() == true)
        policy.adSkipped()
        #expect(policy.registerShot() == true)
    }

    @Test func ageGate() {
        let now = Calendar(identifier: .gregorian).date(from: DateComponents(year: 2026, month: 11, day: 12))!
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = .gmt
        #expect(AgeGate.isAdult(birthYear: 2007, now: now, calendar: calendar))
        #expect(!AgeGate.isAdult(birthYear: 2008, now: now, calendar: calendar))
        #expect(!AgeGate.isAdult(birthYear: 0, now: now, calendar: calendar))
    }
}
