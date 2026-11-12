import Testing
import Foundation
@testable import CarSpot

/// "Festeggia una sola volta": livello superato e righe di missione appena riscattate.
struct CelebratedLevelsTests {
    private let store = CelebratedLevels(defaults: UserDefaults(suiteName: "test.\(UUID().uuidString)")!)

    @Test func primoSguardoSenzaFesta() {
        #expect(store.observe(level: 7, owner: "u1", restoring: false, justRestored: false) == nil)
        #expect(store.observe(level: 7, owner: "u1", restoring: false, justRestored: false) == nil)
    }

    @Test func festeggiaUnaVolta() {
        _ = store.observe(level: 3, owner: "u1", restoring: false, justRestored: false)
        #expect(store.observe(level: 4, owner: "u1", restoring: false, justRestored: false) == 4)
        #expect(store.observe(level: 4, owner: "u1", restoring: false, justRestored: false) == nil)
    }

    @Test func piuLivelliInsiemeUnaSolaFesta() {
        _ = store.observe(level: 2, owner: "u1", restoring: false, justRestored: false)
        #expect(store.observe(level: 6, owner: "u1", restoring: false, justRestored: false) == 6)
        #expect(store.observe(level: 5, owner: "u1", restoring: false, justRestored: false) == nil)
    }

    @Test func ripristinoNonFesteggia() {
        // Login: profilo azzerato a livello 1, poi il pull porta il livello vero.
        _ = store.observe(level: 1, owner: "u1", restoring: false, justRestored: false)
        #expect(store.observe(level: 12, owner: "u1", restoring: true, justRestored: false) == nil)
        #expect(store.observe(level: 12, owner: "u1", restoring: false, justRestored: true) == nil)
        #expect(store.observe(level: 12, owner: "u1", restoring: false, justRestored: false) == nil)
        #expect(store.observe(level: 13, owner: "u1", restoring: false, justRestored: false) == 13)
    }

    @Test func riscattoAnnullatoNonRipeteLaFesta() {
        _ = store.observe(level: 4, owner: "u1", restoring: false, justRestored: false)
        #expect(store.observe(level: 5, owner: "u1", restoring: false, justRestored: false) == 5)
        // Il server toglie i PE (livello 4), poi tornano: il 5 è già stato festeggiato.
        #expect(store.observe(level: 4, owner: "u1", restoring: false, justRestored: false) == nil)
        #expect(store.observe(level: 5, owner: "u1", restoring: false, justRestored: false) == nil)
    }

    @Test func utentiSeparati() {
        _ = store.observe(level: 5, owner: "u1", restoring: false, justRestored: false)
        #expect(store.observe(level: 2, owner: "u2", restoring: false, justRestored: false) == nil)
        #expect(store.observe(level: 3, owner: "u2", restoring: false, justRestored: false) == 3)
        #expect(store.observe(level: 6, owner: "u1", restoring: false, justRestored: false) == 6)
    }
}

/// Un avanzo appena riscattato resta visibile il tempo dell'animazione.
struct MissionLingerTests {
    private let calendar: Calendar = {
        var c = Calendar(identifier: .gregorian)
        c.firstWeekday = 2
        c.minimumDaysInFirstWeek = 4
        c.timeZone = TimeZone(identifier: "Europe/Rome")!
        return c
    }()

    private func date(_ day: Int, _ hour: Int) -> Date {
        calendar.date(from: DateComponents(year: 2026, month: 10, day: day, hour: hour))!
    }

    private func build(claimed: Set<String> = [], keep: Set<String> = []) -> MissionSegment? {
        MissionBoard.build(cards: [MissionCard(make: "Fiat", model: "Panda", capturedAt: date(22, 10))],
                           ownerId: "", claimed: claimed, seen: [], keep: keep, community: [],
                           region: "IT", now: date(23, 12), calendar: calendar).first
    }

    @Test func avanzoAppenaRiscattatoResta() throws {
        let leftover = try #require(build()?.leftovers.first { $0.mission.missionId == "d_cards" })
        let id = leftover.mission.id
        let kept = try #require(build(claimed: [id], keep: [id])?.leftovers.first { $0.id == id })
        #expect(kept.claimed)
        #expect(build(claimed: [id])?.leftovers.contains { $0.id == id } == false)
    }
}
