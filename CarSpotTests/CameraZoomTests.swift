import Testing
@testable import CarSpot

/// Tasti di zoom per le combinazioni di obiettivi degli iPhone.
struct CameraZoomTests {
    @Test func triplaCameraPro() {
        #expect(CameraController.presets(lower: 0.5, upper: 10, lenses: [1, 5]) == [0.5, 1, 5])
    }

    @Test func soloGrandangoloAggiungeIlDueDigitale() {
        #expect(CameraController.presets(lower: 1, upper: 10, lenses: []) == [1, 2])
    }

    @Test func ultraGrandangoloSenzaTele() {
        #expect(CameraController.presets(lower: 0.5, upper: 10, lenses: [1]) == [0.5, 1, 2])
    }

    @Test func taglioOltreIlMassimo() {
        #expect(CameraController.presets(lower: 1, upper: 1.5, lenses: []) == [1])
    }
}
