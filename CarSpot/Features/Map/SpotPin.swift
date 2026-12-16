import SwiftUI
import SwiftData
import MapKit

/// Un segnaposto della mappa: una carta con la posizione esatta dello scatto.
/// Esiste solo in memoria: le coordinate non vanno mai in cloud, analytics o log.
struct SpotPin: Identifiable, Equatable, Sendable {
    let id: UUID
    let latitude: Double
    let longitude: Double
    let rarity: Rarity
    /// "Marca Modello" per VoiceOver.
    let title: String
    let area: String

    var coordinate: CLLocationCoordinate2D {
        CLLocationCoordinate2D(latitude: latitude, longitude: longitude)
    }

    /// Una frase sola: "Ferrari 488, rarità Epica, Vanchiglia".
    var accessibilityLabel: String {
        let rarityText = String(localized: "rarità \(rarity.localizedName)")
        return [title, rarityText, area].filter { !$0.isEmpty }.joined(separator: ", ")
    }
}

/// Segnaposto con una rarità (per il colore dei gruppi).
protocol RarityAnnotation: MKAnnotation {
    var rarity: Rarity { get }
}

/// Segnaposto sulla `MKMapView`.
final class SpotAnnotation: NSObject, RarityAnnotation {
    let pin: SpotPin
    var coordinate: CLLocationCoordinate2D { pin.coordinate }
    var rarity: Rarity { pin.rarity }
    /// Fumetto al tocco: "Ferrari 488" / "Epica · Vanchiglia".
    var title: String? { pin.title }
    var subtitle: String? { [rarity.localizedName, pin.area].filter { !$0.isEmpty }.joined(separator: " · ") }
    init(pin: SpotPin) { self.pin = pin }
}

/// Spot di un altro utente: al centro della sua cella (~50 m), mai la posizione esatta.
final class CommunityAnnotation: NSObject, RarityAnnotation {
    let spot: CommunitySpot
    let rarity: Rarity
    let coordinate: CLLocationCoordinate2D

    init(spot: CommunitySpot) {
        self.spot = spot
        rarity = Rarity(rawValue: spot.rarity) ?? .comune
        coordinate = CLLocationCoordinate2D(latitude: spot.cellLat, longitude: spot.cellLon)
    }

    var title: String? { "\(spot.make) \(spot.model)" }
    var subtitle: String? {
        [rarity.localizedName, spot.spottedArea ?? ""].filter { !$0.isEmpty }.joined(separator: " · ")
    }

    /// "Ferrari 488, rarità Epica, Vanchiglia, spot della Community".
    var spokenLabel: String {
        let parts = ["\(spot.make) \(spot.model)", String(localized: "rarità \(rarity.localizedName)"),
                     spot.spottedArea ?? "", String(localized: "spot della Community")]
        return parts.filter { !$0.isEmpty }.joined(separator: ", ")
    }
}

/// Tiene allineati i segnaposti della mappa alle carte in SwiftData, senza ricreare la
/// `MKMapView`: la view è invisibile, osserva `@Query` e a ogni cambio (salvataggio,
/// cancellazione, rarità) passa all'host solo l'elenco aggiornato.
///
/// Le ripetizioni (`isRepeat`, stessa auto) restano fuori: stesso posto della prima
/// cattura, 0 punti e già escluse da Collezione e obiettivi. Sulla mappa farebbero solo
/// rumore e gonfierebbero i raggruppamenti.
struct MapPinsFeed: View {
    let host: MapHost
    /// Filtro della tab Mappa (nil = tutte le rarità).
    let rarity: Rarity?

    @Query private var cards: [StoredCard]
    @Environment(\.modelContext) private var modelContext

    init(host: MapHost, rarity: Rarity?) {
        self.host = host
        self.rarity = rarity
        var descriptor = FetchDescriptor<StoredCard>(
            predicate: #Predicate { $0.latitude != nil && $0.longitude != nil && !$0.isRepeat })
        // La foto (file esterno) non serve alla mappa: non si carica.
        descriptor.propertiesToFetch = [
            \.id, \.make, \.model, \.rarityRaw, \.spottedArea, \.latitude, \.longitude, \.isRepeat,
        ]
        _cards = Query(descriptor)
    }

    private var pins: [SpotPin] {
        cards.compactMap { card in
            guard let spot = card.spotCoordinate, rarity == nil || card.rarity == rarity else { return nil }
            return SpotPin(id: card.id, latitude: spot.latitude, longitude: spot.longitude,
                           rarity: card.rarity, title: "\(card.make) \(card.model)",
                           area: card.spottedArea)
        }
    }

    var body: some View {
        Color.clear
            .accessibilityHidden(true)
            .onChange(of: pins, initial: true) { _, new in
                host.modelContainer = modelContext.container
                host.apply(pins: new)
            }
    }
}
