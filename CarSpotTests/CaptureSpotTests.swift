import Testing
@testable import CarSpot

/// Zona e attesa della posizione al salvataggio di una cattura.
@MainActor
struct CaptureSpotTests {

    @Test func zonaSalvata() {
        #expect(CaptureViewModel.savedArea("Brera", fromCamera: true) == "Brera")
        #expect(CaptureViewModel.savedArea(nil, fromCamera: true) == "")
        // Foto dalla libreria: il quartiere di adesso sarebbe falso.
        #expect(CaptureViewModel.savedArea("Brera", fromCamera: false) == "")
    }

    @Test func attesaNonSuperaIlTetto() async {
        let start = ContinuousClock.now
        await CaptureViewModel.wait(upTo: .milliseconds(200)) { false }
        let elapsed = ContinuousClock.now - start
        #expect(elapsed >= .milliseconds(200) && elapsed < .seconds(2))
    }

    @Test func attesaFinisceSubitoSePronta() async {
        let start = ContinuousClock.now
        await CaptureViewModel.wait(upTo: .seconds(5)) { true }
        #expect(ContinuousClock.now - start < .seconds(1))
    }
}
