import Foundation
import Testing
@testable import CarSpot

struct CommunityCellTests {
    /// Distanza approssimata in metri (equirettangolare: basta a queste scale).
    private func meters(_ a: SpotCoordinate, _ b: SpotCoordinate) -> Double {
        let dLat = (a.latitude - b.latitude) * 111_320
        let dLon = (a.longitude - b.longitude) * 111_320 * cos(a.latitude * .pi / 180)
        return (dLat * dLat + dLon * dLon).squareRoot()
    }

    @Test func centerIsDeterministicAndStable() throws {
        let point = try #require(SpotCoordinate(latitude: 45.0703, longitude: 7.6869))
        let first = try #require(CommunityCell.center(latitude: point.latitude, longitude: point.longitude))
        let again = try #require(CommunityCell.center(latitude: point.latitude, longitude: point.longitude))
        #expect(first == again)
        // Il centro sta nella sua stessa cella.
        let ofCenter = try #require(CommunityCell.center(latitude: first.latitude, longitude: first.longitude))
        #expect(meters(first, ofCenter) < 0.01)
        // Mai più lontano di mezza diagonale.
        #expect(meters(point, first) <= CommunityCell.sizeMeters * 0.75)
    }

    @Test func nearbyPointsShareTheCellAndFarOnesDoNot() throws {
        let a = try #require(CommunityCell.center(latitude: 45.07030, longitude: 7.68690))
        let b = try #require(CommunityCell.center(latitude: 45.07031, longitude: 7.68691))
        #expect(a == b)
        let far = try #require(CommunityCell.center(latitude: 45.07130, longitude: 7.68690))
        #expect(a != far)
    }

    /// Cella del territorio (250 m): contiene il punto e i suoi bordi misurano il lato.
    @Test func territoryCellContainsThePointAndHasTheRightSize() throws {
        let (lat, lon) = (45.0703, 7.6869)
        let cell = try #require(CommunityCell.cell(latitude: lat, longitude: lon, sizeMeters: MapHost.territoryMeters))
        #expect(abs(lat - cell.center.latitude) <= cell.halfLat)
        #expect(abs(lon - cell.center.longitude) <= cell.halfLon)
        let east = try #require(SpotCoordinate(latitude: cell.center.latitude,
                                               longitude: cell.center.longitude + cell.halfLon))
        #expect(abs(meters(cell.center, east) * 2 - MapHost.territoryMeters) < 1)
    }

    @Test func invalidCoordinatesGiveNoCell() {
        #expect(CommunityCell.center(latitude: .nan, longitude: 7) == nil)
        #expect(CommunityCell.center(latitude: 91, longitude: 7) == nil)
    }

    @Test func sharingIsOptInAndNotRetroactive() throws {
        let defaults = try #require(UserDefaults(suiteName: "CommunityCellTests"))
        defaults.removePersistentDomain(forName: "CommunityCellTests")
        let before = Date.now.addingTimeInterval(-60)
        let later = Date.now.addingTimeInterval(60)
        func cell(_ date: Date, _ user: String) -> SpotCoordinate? {
            CommunitySharing.cell(latitude: 45, longitude: 7, capturedAt: date, userId: user, defaults: defaults)
        }
        #expect(cell(later, "a") == nil)

        CommunitySharing.setEnabled(true, userId: "a", defaults: defaults)
        #expect(cell(before, "a") == nil)
        #expect(cell(later, "a") != nil)
        #expect(cell(later, "b") == nil)

        CommunitySharing.setEnabled(false, userId: "a", defaults: defaults)
        #expect(CommunitySharing.needsServerClear(userId: "a", defaults: defaults))
        #expect(!CommunitySharing.needsServerClear(userId: "b", defaults: defaults))
        #expect(cell(later, "a") == nil)
    }
}
