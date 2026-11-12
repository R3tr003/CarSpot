import Foundation
import Testing
@testable import CarSpot

/// Istantanea del profilo per l'avvio veloce: solo dello stesso utente, via al logout.
struct ProfileSnapshotTests {
    private func makeDefaults() -> UserDefaults {
        let name = "ProfileSnapshotTests.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: name)!
        defaults.removePersistentDomain(forName: name)
        return defaults
    }

    @Test func roundTripPerLoStessoUtente() throws {
        let defaults = makeDefaults()
        let version = Date(timeIntervalSince1970: 1_800_000_000)
        ProfileSnapshot(userId: "user_a", username: "spotter", avatarPath: "user_a/avatar.jpg",
                        avatarUpdatedAt: version).save(to: defaults)

        let loaded = try #require(ProfileSnapshot.load(userId: "user_a", from: defaults))
        #expect(loaded.username == "spotter")
        #expect(loaded.avatarPath == "user_a/avatar.jpg")
        #expect(loaded.avatarUpdatedAt == version)
    }

    @Test func altroUtenteNonVedeLIstantanea() {
        let defaults = makeDefaults()
        ProfileSnapshot(userId: "user_a", username: "spotter").save(to: defaults)
        #expect(ProfileSnapshot.load(userId: "user_b", from: defaults) == nil)
    }

    @Test func logoutCancella() {
        let defaults = makeDefaults()
        ProfileSnapshot(userId: "user_a", username: "spotter").save(to: defaults)
        ProfileSnapshot.clear(from: defaults)
        #expect(ProfileSnapshot.load(userId: "user_a", from: defaults) == nil)
    }

    @Test func datiCorrottiIgnorati() {
        let defaults = makeDefaults()
        defaults.set(Data("non json".utf8), forKey: ProfileSnapshot.key)
        #expect(ProfileSnapshot.load(userId: "user_a", from: defaults) == nil)
    }
}
