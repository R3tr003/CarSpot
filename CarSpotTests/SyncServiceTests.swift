import Foundation
import SwiftData
import Supabase
import Testing
@testable import CarSpot

/// Cloud finto: tiene le carte per id (insert idempotente, come il server).
private actor FakeCloudStore: CloudStore {
    private(set) var cards: [UUID: CloudCard] = [:]
    private(set) var insertCalls = 0
    private(set) var uploads = 0
    private(set) var stopCalls = 0
    private var failingInserts = 0
    private var profile: CloudProfile?
    private var claimError: PostgrestError?

    func failInserts(_ count: Int) { failingInserts = count }
    func setProfile(_ value: CloudProfile) { profile = value }
    func rejectClaims() { claimError = PostgrestError(code: "P0001", message: "rifiutato") }

    func insertCard(_ card: CloudCard) async throws {
        insertCalls += 1
        if failingInserts > 0 {
            failingInserts -= 1
            throw URLError(.notConnectedToInternet)
        }
        cards[card.id] = card
    }
    func uploadPhoto(_ data: Data, path: String) async throws { uploads += 1 }
    func downloadPhoto(path: String) async throws -> Data { Data() }
    func fetchCards(createdAfter: Date?, offset: Int, limit: Int) async throws -> [CloudCard] {
        offset == 0 ? Array(cards.values) : []
    }
    func fetchProfile(userId: String) async throws -> CloudProfile? { profile }
    func insertMissionClaim(_ claim: CloudMissionClaim) async throws {
        if let claimError { throw claimError }
    }
    func fetchMissionClaims(sinceDay: String) async throws -> [CloudMissionClaim] { [] }
    func fetchBadges() async throws -> [String] { [] }
    // Fallisce: così i test non sovrascrivono la cache su disco delle missioni comuni.
    func fetchCommunityMissions(endingAfter day: String) async throws -> [CommunityMission] {
        throw URLError(.notConnectedToInternet)
    }
    func fetchCommunitySpots(minLat: Double, minLon: Double, maxLat: Double, maxLon: Double) async throws -> [CommunitySpot] { [] }
    func fetchCommunityHotspots(minLat: Double, minLon: Double, maxLat: Double, maxLon: Double,
                                zoneMeters: Int) async throws -> [CommunityHotspot] { [] }
    func fetchCommunityAreas(_ names: [String]) async throws -> [CommunityArea] { [] }
    func stopCommunitySharing() async throws { stopCalls += 1 }
}

@MainActor
struct SyncServiceTests {
    private struct Rig {
        let container: ModelContainer
        let defaults: UserDefaults
        let cloud = FakeCloudStore()

        @MainActor var context: ModelContext { container.mainContext }
        @MainActor func service() -> SyncService {
            SyncService(container: container, store: cloud, defaults: defaults)
        }
        @MainActor func cards() throws -> [StoredCard] { try context.fetch(FetchDescriptor<StoredCard>()) }
        /// Carta nuova con posizione, scattata "dopo" l'eventuale attivazione della condivisione.
        @MainActor func newCard(owner: String = "") -> StoredCard {
            let card = StoredCard(make: "Fiat", model: "Panda", year: 2020, rarity: .comune, colorName: "",
                                  power: 1, agility: 1, presence: 1, spottedArea: "",
                                  capturedAt: .now.addingTimeInterval(60))
            card.ownerId = owner
            card.latitude = 45.0703
            card.longitude = 7.6869
            context.insert(card)
            return card
        }
    }

    private func rig() throws -> Rig {
        let suite = "SyncServiceTests.\(UUID().uuidString)"
        let container = try ModelContainer(
            for: StoredCard.self, PlayerProfile.self,
            configurations: ModelConfiguration(isStoredInMemoryOnly: true))
        return Rig(container: container, defaults: try #require(UserDefaults(suiteName: suite)))
    }

    @Test func accountChangeKeepsOnlyOwnCards() async throws {
        let rig = try rig()
        PlayerStore.profile(rig.context).ownerId = "a"
        _ = rig.newCard(owner: "a")
        let mine = rig.newCard(owner: "b").id
        await rig.service().signedIn(userId: "b")
        #expect(try rig.cards().map(\.id) == [mine])
        #expect(PlayerStore.profile(rig.context).ownerId == "b")
    }

    @Test func failedPushStaysPendingAndRetriesWithoutDuplicates() async throws {
        let rig = try rig()
        let service = rig.service()
        await service.signedIn(userId: "a")
        await rig.cloud.failInserts(1)
        let card = rig.newCard()
        card.photo = Data([1])
        await service.didSave(card)
        #expect(card.syncState == .pending)

        await service.syncNow(force: true)
        #expect(card.syncState == .synced)
        #expect(await rig.cloud.insertCalls == 2)
        #expect(await rig.cloud.uploads == 1)
        #expect(await rig.cloud.cards.count == 1)
        #expect(try rig.cards().count == 1)
    }

    @Test func rejectedClaimIsRevertedAndReported() async throws {
        let rig = try rig()
        let service = rig.service()
        await service.signedIn(userId: "a")
        let profile = PlayerStore.profile(rig.context)
        profile.xp = 150
        profile.claimedMissions = ["m"]
        let now = Date.now.timeIntervalSinceReferenceDate
        let json = """
        {"identity":"m","period":"day","periodStart":"2026-01-01","missionId":"x","goal":1,\
        "windowStart":\(now),"deadline":\(now + 3600),"reward":100,"title":"T"}
        """
        let payload = try JSONDecoder().decode(MissionClaimPayload.self, from: Data(json.utf8))
        await rig.cloud.rejectClaims()
        await service.didClaimMission(payload)

        #expect(profile.xp == 50)
        #expect(profile.claimedMissions.isEmpty)
        #expect(profile.pendingMissionClaims.isEmpty)
        #expect(service.claimRejections == [ClaimRejection(id: "m", title: "T", reward: 100, expired: false)])
    }

    @Test func profilePullKeepsLocalPointsWhileSomethingIsPending() async throws {
        let rig = try rig()
        let service = rig.service()
        await service.signedIn(userId: "a")
        PlayerStore.profile(rig.context).xp = 50
        await rig.cloud.setProfile(CloudProfile(xp: 999, currency: 9, level: 1))
        await rig.cloud.failInserts(2)
        await service.didSave(rig.newCard())
        await service.syncNow(force: true)
        #expect(PlayerStore.profile(rig.context).xp == 50)

        await service.syncNow(force: true)
        #expect(PlayerStore.profile(rig.context).xp == 999)
    }

    @Test func noCellWhenSharingIsOff() async throws {
        let rig = try rig()
        let service = rig.service()
        await service.signedIn(userId: "a")
        let card = rig.newCard()
        await service.didSave(card)
        let sent = try #require(await rig.cloud.cards[card.id])
        #expect(sent.cellLat == nil && sent.cellLon == nil)
    }

    @Test func sharingAndPendingStopBelongToTheirAccount() async throws {
        let rig = try rig()
        let service = rig.service()
        await service.signedIn(userId: "a")
        await service.setCommunitySharing(true)
        let shared = rig.newCard()
        await service.didSave(shared)
        #expect(await rig.cloud.cards[shared.id]?.cellLat != nil)

        // Spenta senza rete all'uscita: l'ordine resta in coda per "a".
        CommunitySharing.setEnabled(false, userId: "a", defaults: rig.defaults)
        service.signedOutExplicitly()
        await service.signedIn(userId: "b")
        let other = rig.newCard()
        await service.didSave(other)
        #expect(await rig.cloud.cards[other.id]?.cellLat == nil)
        #expect(await rig.cloud.stopCalls == 0)

        service.signedOutExplicitly()
        await service.signedIn(userId: "a")
        #expect(await rig.cloud.stopCalls == 1)
        #expect(!CommunitySharing.needsServerClear(userId: "a", defaults: rig.defaults))

        // Accesa da "a": "b" la trova spenta.
        await service.setCommunitySharing(true)
        service.signedOutExplicitly()
        await service.signedIn(userId: "b")
        #expect(!CommunitySharing.isEnabled(userId: "b", defaults: rig.defaults))
        let third = rig.newCard()
        await service.didSave(third)
        #expect(await rig.cloud.cards[third.id]?.cellLat == nil)
    }

    @Test func legacySettingsGoOnlyToTheLocalOwner() throws {
        let rig = try rig()
        rig.defaults.set(true, forKey: "communitySharing")
        rig.defaults.set(1990, forKey: AgeGate.legacyKey)
        PlayerStore.profile(rig.context).ownerId = "a"
        _ = rig.service()
        #expect(CommunitySharing.isEnabled(userId: "a", defaults: rig.defaults))
        #expect(!CommunitySharing.isEnabled(userId: "b", defaults: rig.defaults))
        #expect(rig.defaults.integer(forKey: AgeGate.birthYearKey(for: "a")) == 1990)
        #expect(rig.defaults.integer(forKey: AgeGate.birthYearKey(for: "b")) == 0)
        #expect(rig.defaults.object(forKey: "communitySharing") == nil)
        #expect(rig.defaults.object(forKey: AgeGate.legacyKey) == nil)
    }
}
