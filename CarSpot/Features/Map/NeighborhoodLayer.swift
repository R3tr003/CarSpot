import MapKit
import UIKit

/// Confini dei quartieri in vista, in un solo overlay sotto le celle del territorio.
/// Tutti liberi per ora: grigio chiaro (ADR 0003). Il colore di chi li conquista arriverà
/// con la conquista.
final class NeighborhoodsOverlay: MKMultiPolygon {}

/// Nome di un quartiere: solo testo, non si tocca e non si raggruppa.
final class NeighborhoodLabel: NSObject, MKAnnotation {
    let coordinate: CLLocationCoordinate2D
    let title: String?

    init(_ neighborhood: Neighborhood) {
        coordinate = CLLocationCoordinate2D(latitude: neighborhood.labelLat, longitude: neighborhood.labelLon)
        title = neighborhood.name
    }
}

final class NeighborhoodLabelView: MKAnnotationView {
    static let reuseID = "neighborhood"
    private let label = UILabel()

    override init(annotation: MKAnnotation?, reuseIdentifier: String?) {
        super.init(annotation: annotation, reuseIdentifier: reuseIdentifier)
        // I tocchi passano alla mappa; i segnaposto hanno sempre la precedenza.
        isEnabled = false
        isUserInteractionEnabled = false
        displayPriority = .defaultLow
        zPriority = .min
        collisionMode = .rectangle
        label.font = .preferredFont(forTextStyle: .caption1)
        label.adjustsFontForContentSizeCategory = true
        label.textColor = UIColor(CSColor.inkSecondary)
        label.numberOfLines = 2
        label.textAlignment = .center
        addSubview(label)
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) non supportato") }

    override func prepareForDisplay() {
        super.prepareForDisplay()
        label.text = annotation?.title ?? nil
        let size = label.sizeThatFits(CGSize(width: 110, height: CGFloat.greatestFiniteMagnitude))
        bounds = CGRect(origin: .zero, size: size)
        label.frame = bounds
    }
}

/// Carica e disegna i quartieri del riquadro visibile sulla mappa condivisa.
@MainActor
final class NeighborhoodLayer {
    /// Nomi solo da vicino, altrimenti coprono la mappa.
    private static let labelSide = 0.06

    /// `nil` per ospiti e senza backend: nessun quartiere.
    var service: (any NeighborhoodService)?

    private var loaded: MapBox?
    private var overlay: NeighborhoodsOverlay?
    private var labels: [NeighborhoodLabel] = []
    private var labelsShown = false
    private var loading: Task<Void, Never>?

    /// Da chiamare a ogni cambio di regione della mappa.
    func update(_ mapView: MKMapView) {
        let visible = MapBox(mapView.region)
        guard visible.side <= MapBox.maxVisibleSide else {
            loading?.cancel()
            clear(mapView)
            return
        }
        showLabels(visible.side <= Self.labelSide, on: mapView)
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
        labels = found.map(NeighborhoodLabel.init)
        let shapes = found.flatMap(\.shapes)
        if !shapes.isEmpty {
            let new = NeighborhoodsOverlay(shapes)
            overlay = new
            // In fondo: il territorio e le zone calde restano sopra.
            mapView.insertOverlay(new, at: 0, level: .aboveRoads)
        }
        showLabels(MapBox(mapView.region).side <= Self.labelSide, on: mapView)
    }

    private func showLabels(_ on: Bool, on mapView: MKMapView) {
        guard on != labelsShown else { return }
        labelsShown = on
        if on { mapView.addAnnotations(labels) } else { mapView.removeAnnotations(labels) }
    }

    private func clear(_ mapView: MKMapView) {
        showLabels(false, on: mapView)
        if let overlay { mapView.removeOverlay(overlay) }
        overlay = nil
        labels = []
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
