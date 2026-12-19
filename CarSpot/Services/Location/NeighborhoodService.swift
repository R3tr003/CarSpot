import Foundation
import Supabase

/// Quartiere con i confini veri (`public.neighborhoods`, ADR 0003): dati pubblici, uguali per tutti.
struct Neighborhood: Decodable, Sendable, Identifiable {
    let id: UUID
    let name: String
    let city: String
    /// Punto interno dove scrivere il nome.
    let labelLat: Double
    let labelLon: Double
    /// Coordinate GeoJSON di un MultiPolygon: poligoni → anelli (il primo è il bordo, gli altri
    /// sono buchi) → punti `[lon, lat]`.
    let polygons: [[[[Double]]]]

    enum CodingKeys: String, CodingKey {
        case id, name, city, polygons
        case labelLat = "label_lat"
        case labelLon = "label_lon"
    }
}

/// Riquadro della mappa in gradi.
struct MapBox: Sendable, Equatable {
    var minLat, minLon, maxLat, maxLon: Double

    /// Oltre questo lato i quartieri sono troppo piccoli da leggere: non si caricano.
    static let maxVisibleSide = 0.35
    /// Tacche della griglia per grado (0,05° ≈ 5 km). Con `maxVisibleSide` si resta sotto il tetto
    /// del server, 0,5° per lato.
    private static let gridPerDegree = 20.0

    var side: Double { max(maxLat - minLat, maxLon - minLon) }

    func contains(_ other: MapBox) -> Bool {
        minLat <= other.minLat && minLon <= other.minLon && maxLat >= other.maxLat && maxLon >= other.maxLon
    }

    /// Riquadro da chiedere al server: allargato alle linee di una griglia fissa di ~5 km. La mappa
    /// parte centrata sull'utente: il riquadro vero ne rivelerebbe la posizione.
    var snapped: MapBox {
        func down(_ v: Double) -> Double { (v * Self.gridPerDegree).rounded(.down) / Self.gridPerDegree }
        func up(_ v: Double) -> Double { (v * Self.gridPerDegree).rounded(.up) / Self.gridPerDegree }
        return MapBox(minLat: max(-90, down(minLat)), minLon: max(-180, down(minLon)),
                      maxLat: min(90, up(maxLat)), maxLon: min(180, up(maxLon)))
    }

    /// Serve una nuova richiesta: si è usciti da ciò che è caricato, oppure ci si è avvicinati
    /// tanto che i confini semplificati per il riquadro grande sarebbero grossolani.
    func needsLoad(loaded: MapBox?) -> Bool {
        guard let loaded else { return true }
        return !loaded.contains(self) || loaded.side > snapped.side * 2.5
    }
}

protocol NeighborhoodService: Sendable {
    /// Quartieri che toccano il riquadro (al massimo 0,5° per lato).
    func neighborhoods(in box: MapBox) async throws -> [Neighborhood]
}

struct SupabaseNeighborhoodService: NeighborhoodService {
    let client: SupabaseClient

    func neighborhoods(in box: MapBox) async throws -> [Neighborhood] {
        try await client.rpc("neighborhoods_in_view", params: [
            "min_lat": box.minLat, "min_lon": box.minLon, "max_lat": box.maxLat, "max_lon": box.maxLon,
        ]).execute().value
    }
}
