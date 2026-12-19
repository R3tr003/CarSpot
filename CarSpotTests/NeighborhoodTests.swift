import Foundation
import MapKit
import Testing
@testable import CarSpot

/// Quartieri sulla mappa: riquadro chiesto al server e confini.
struct NeighborhoodTests {
    private let milano = MapBox(minLat: 45.4612, minLon: 9.1831, maxLat: 45.4693, maxLon: 9.1907)

    @Test func riquadroArrotondatoNonRivelaLaPosizione() {
        let box = milano.snapped
        #expect(box.contains(milano))
        // Spostarsi di poco dentro la stessa maglia dà la stessa identica richiesta.
        let nearby = MapBox(minLat: 45.4701, minLon: 9.1702, maxLat: 45.4782, maxLon: 9.1778)
        #expect(nearby.snapped == box)
    }

    @Test func riquadroSempreSottoIlTettoDelServer() {
        for offset in stride(from: 0.0, to: 0.05, by: 0.003) {
            let side = MapBox.maxVisibleSide
            let box = MapBox(minLat: 41.7 + offset, minLon: 12.3 + offset,
                             maxLat: 41.7 + offset + side, maxLon: 12.3 + offset + side)
            #expect(box.snapped.side < 0.5)
        }
    }

    @Test func caricaSoloQuandoServe() {
        #expect(milano.needsLoad(loaded: nil))
        #expect(!milano.needsLoad(loaded: milano.snapped))
        let roma = MapBox(minLat: 41.88, minLon: 12.48, maxLat: 41.89, maxLon: 12.49)
        #expect(roma.needsLoad(loaded: milano.snapped))
        // Da lontano a vicino: confini più precisi.
        let wide = MapBox(minLat: 45.3, minLon: 9.0, maxLat: 45.65, maxLon: 9.35)
        #expect(milano.needsLoad(loaded: wide.snapped))
    }

    @Test func confiniConBuco() throws {
        let json = """
        [{"id":"7d9f3a52-5f0f-4a0e-9d1e-0f2a3b4c5d6e","name":"Brera","city":"Milano",
          "label_lat":45.47,"label_lon":9.18,
          "polygons":[[[[9.0,45.0],[9.4,45.0],[9.4,45.4],[9.0,45.0]],
                       [[9.1,45.1],[9.2,45.1],[9.2,45.2],[9.1,45.1]]],
                      [[[8.0,44.0],[8.1,44.0]]]]}]
        """
        let found = try JSONDecoder().decode([Neighborhood].self, from: Data(json.utf8))
        let shapes = try #require(found.first).shapes
        // Il secondo poligono ha due soli punti: si salta.
        #expect(shapes.count == 1)
        #expect(shapes.first?.interiorPolygons?.count == 1)
        #expect(abs((shapes.first?.points()[0].coordinate.longitude ?? 0) - 9.0) < 0.0001)
    }
}
