import MapKit
import UIKit

/// Confini dei quartieri in vista, in un solo overlay sotto le celle del territorio.
/// Tutti liberi per ora: grigio chiaro (ADR 0003). Il colore di chi li conquista arriverà
/// con la conquista. Niente nomi nostri: li scrive già la mappa di Apple (decisione utente
/// 2026-12-19); MapKit invece non dà i confini, che servono alla conquista.
final class NeighborhoodsOverlay: MKMultiPolygon {}

/// Carica e disegna i quartieri del riquadro visibile sulla mappa condivisa.
@MainActor
final class NeighborhoodLayer {
    /// `nil` per ospiti e senza backend: nessun quartiere.
    var service: (any NeighborhoodService)?

    private var loaded: MapBox?
    private var overlay: NeighborhoodsOverlay?
    private var loading: Task<Void, Never>?

    /// Da chiamare a ogni cambio di regione della mappa.
    func update(_ mapView: MKMapView) {
        let visible = MapBox(mapView.region)
        guard visible.side <= MapBox.maxVisibleSide else {
            loading?.cancel()
            clear(mapView)
            return
        }
        guard let service, visible.needsLoad(loaded: loaded) else { return }
        loading?.cancel()
        loading = Task { [weak self, weak mapView] in
            // La mappa in movimento manda molte regioni: si carica quando si ferma.
            try? await Task.sleep(for: .milliseconds(300))
            guard !Task.isCancelled else { return }
            let box = visible.snapped
            do {
                let found = try await service.neighborhoods(in: box)
                guard !Task.isCancelled, let self, let mapView else { return }
                self.show(found, box: box, on: mapView)
            } catch {
                // Accessori: offline la mappa resta com'è e si riprova al prossimo spostamento.
                if !Task.isCancelled { AppServices.errors.record(error, area: .sync, step: "neighborhoods") }
            }
        }
    }

    static func renderer(for overlay: NeighborhoodsOverlay) -> MKOverlayRenderer {
        let renderer = MKMultiPolygonRenderer(multiPolygon: overlay)
        let gray = UIColor(CSColor.inkTertiary)
        renderer.fillColor = gray.withAlphaComponent(0.06)
        renderer.strokeColor = gray.withAlphaComponent(0.55)
        renderer.lineWidth = 1
        return renderer
    }

    private func show(_ found: [Neighborhood], box: MapBox, on mapView: MKMapView) {
        clear(mapView)
        loaded = box
        let shapes = found.flatMap(\.shapes)
        if !shapes.isEmpty {
            let new = NeighborhoodsOverlay(shapes)
            overlay = new
            // In fondo: il territorio e le zone calde restano sopra.
            mapView.insertOverlay(new, at: 0, level: .aboveRoads)
        }
    }

    private func clear(_ mapView: MKMapView) {
        if let overlay { mapView.removeOverlay(overlay) }
        overlay = nil
        loaded = nil
    }
}

extension MapBox {
    init(_ region: MKCoordinateRegion) {
        self.init(minLat: region.center.latitude - region.span.latitudeDelta / 2,
                  minLon: region.center.longitude - region.span.longitudeDelta / 2,
                  maxLat: region.center.latitude + region.span.latitudeDelta / 2,
                  maxLon: region.center.longitude + region.span.longitudeDelta / 2)
    }
}

extension Neighborhood {
    /// Poligoni MapKit, buchi compresi; gli anelli non validi si saltano.
    var shapes: [MKPolygon] {
        polygons.compactMap { rings in
            let converted = rings.map { ring in
                ring.compactMap { $0.count >= 2 ? CLLocationCoordinate2D(latitude: $0[1], longitude: $0[0]) : nil }
            }
            guard let border = converted.first, border.count >= 3 else { return nil }
            let holes = converted.dropFirst().filter { $0.count >= 3 }
                .map { MKPolygon(coordinates: $0, count: $0.count) }
            return MKPolygon(coordinates: border, count: border.count, interiorPolygons: Array(holes))
        }
    }
}
