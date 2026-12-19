import Foundation
import Testing
@testable import CarSpot

struct SetupStepTests {
    private let all = SetupPending(birthYear: true, camera: true, location: true, community: true, statistics: true)

    @Test func fullSetupAsksInOrder() {
        #expect(SetupStep.sequence(full: true, pending: all, canJoinCommunity: true)
            == [.welcome, .realName, .birthYear, .username, .camera, .location, .community, .statistics, .photo, .done])
    }

    @Test func questionsOnlyAsksAgeBeforeCommunity() {
        #expect(SetupStep.sequence(full: false, pending: all, canJoinCommunity: true)
            == [.camera, .location, .birthYear, .community, .statistics])
    }

    @Test func noCommunityWithoutAge() {
        #expect(!SetupStep.sequence(full: true, pending: all, canJoinCommunity: false).contains(.community))
    }

    @Test func answeredQuestionsAreSkipped() {
        #expect(SetupStep.sequence(full: false, pending: SetupPending(location: true), canJoinCommunity: true) == [.location])
        #expect(SetupPending().isEmpty)
        // Senza anno di nascita la configurazione non è finita.
        #expect(!SetupPending(birthYear: true).isEmpty)
    }

    @Test func communityAgeIsFourteen() throws {
        let now = try #require(Calendar.current.date(from: DateComponents(year: 2026, month: 6, day: 1)))
        #expect(!AgeGate.canJoinCommunity(birthYear: 0, now: now))
        #expect(!AgeGate.canJoinCommunity(birthYear: 2012, now: now))
        #expect(AgeGate.canJoinCommunity(birthYear: 2011, now: now))
    }

    @Test func refusingCommunityKeepsServerData() throws {
        let defaults = try #require(UserDefaults(suiteName: "SetupStepTests"))
        defaults.removePersistentDomain(forName: "SetupStepTests")
        #expect(!CommunitySharing.hasAnswered(userId: "u", defaults: defaults))
        CommunitySharing.answer(false, userId: "u", defaults: defaults)
        #expect(CommunitySharing.hasAnswered(userId: "u", defaults: defaults))
        #expect(!CommunitySharing.needsServerClear(userId: "u", defaults: defaults))
    }
}
