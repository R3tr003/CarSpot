import SwiftUI
import SwiftData
import MapKit

/// Possiede l'UNICA `MKMapView` dell'app. La stessa istanza viene riusata ovunque:
/// cambiando tab la mappa non si ricarica e la camera non si resetta. Sta alla radice
/// del guscio, sotto il pannello di sistema che contiene la `TabView`.
///
/// Mostra le catture reali dell'utente (`SpotPin`, alimentate da `MapPinsFeed`) e dice
/// al guscio quali carte sono state toccate con `onSelectionChange`.
@MainActor
final class MapHost: NSObject, MKMapViewDelegate, UIGestureRecognizerDelegate {
    /// Lazy: `@State ... = MapHost()` si rivaluta a ogni init del guscio e ogni volta
    /// creerebbe (e butterebbe) una mappa vera sul main thread.
    private(set) lazy var mapView = MKMapView()
    private var configured = false
    /// La camera segue l'utente una sola volta, alla prima posizione utile.
    private var followedUser = false

    /// Quanto il pannello di sistema copre la mappa, dal detent scelto nel guscio.
    enum PanelSize: Equatable {
        case height(CGFloat), fraction(CGFloat), full
    }
    /// All'avvio il pannello è a metà (`RootShellView.mediumDetent`).
    private var panel: PanelSize = .fraction(0.5)
    /// Fascia di mappa che resta sempre visibile sopra il pannello (anche a `.large`).
    private let minVisibleMap: CGFloat = 150
    /// Le inquadrature dall'elenco aprono il pannello dello spot a metà: si inquadra per quella.
    private let framingMaxFraction: CGFloat = 0.5
    /// Ultimo margine applicato (il getter di UIKit può includere l'area sicura).
    private var appliedBottomMargin: CGFloat = -1
    /// Lato minimo (in metri) dell'inquadratura del primo centraggio: zoom "quartiere/città".
    private let minFrameMeters: CLLocationDistance = 6_000
    /// Le catture più lontane di così dall'utente non entrano nell'inquadratura iniziale
    /// (una gita a 300 km non deve zoomare via la città in cui sei).
    private let framingRadius: CLLocationDistance = 60_000
    /// Raggruppamento dei segnaposto vicini.
    private static let clusterID = "spot"
    /// Lato (in metri) dell'inquadratura di uno spot scelto dall'elenco: abbastanza vicino
    /// da staccarlo dal suo gruppo.
    private let focusMeters: CLLocationDistance = 400
    /// Lato dell'inquadratura di un segnaposto toccato: vicino, si leggono le strade.
    private let pinZoomMeters: CLLocationDistance = 250
    /// Miniature dei segnaposto, condivise con l'elenco della tab Mappa.
    let thumbnails = PinThumbnails()
    /// Database delle carte, per leggere le foto (lo passa `MapPinsFeed`).
    var modelContainer: ModelContainer?
    /// Selezione cambiata dal codice (elenco della tab): niente haptic, niente doppio avviso.
    private var selectingInCode = false
    private let selectionFeedback = UISelectionFeedbackGenerator()
    /// Il cambio di regione in corso nasce da un gesto dell'utente (non da `setRegion`).
    private var userIsMoving = false
    /// Ultima interazione contata: al massimo una ogni 10 s per le statistiche.
    private var lastInteractionReport: ContinuousClock.Instant?
    private let interactionReportInterval: Duration = .seconds(10)

    /// Carte toccate sulla mappa (vuoto = nessuna selezione). Chiamata sul main actor.
    var onSelectionChange: (@MainActor ([UUID]) -> Void)?
    private var pins: [SpotPin] = []
    private var annotations: [UUID: SpotAnnotation] = [:]
    /// Modalità Community: sulla mappa gli spot degli altri (centro cella) al posto dei propri.
    private(set) var showsCommunity = false
    private var communityAnnotations: [UUID: CommunityAnnotation] = [:]
    /// Zone calde della Community (cerchi sotto le etichette delle strade).
    private var hotspotOverlays: [HotspotCircle] = []
    /// Territorio: le celle con almeno una cattura, in un solo overlay (solo sul telefono).
    private var territoryOverlay: MKMultiPolygon?
    /// Carte di ogni cella del territorio, per il tocco sulla cella.
    private var territoryCells: [TerritoryKey: [UUID]] = [:]
    /// Lato di una cella del territorio in metri. Unico punto da cambiare.
    nonisolated static let territoryMeters: Double = 250
    /// Spot della Community toccati (vuoto = nessuno).
    var onCommunitySelection: (@MainActor ([CommunitySpot]) -> Void)?
    /// Confini dei quartieri sotto a tutto il resto.
    private let neighborhoods = NeighborhoodLayer()
    /// Regione cambiata (gesto o codice): la tab Community ricarica gli spot del riquadro.
    var onRegionChange: (@MainActor (MKCoordinateRegion) -> Void)?
    var visibleRegion: MKCoordinateRegion { mapView.region }
    /// L'inquadratura iniziale è già stata decisa (con la posizione dell'utente o, senza, sulle catture).
    private var framed = false
    private var reduceMotion: Bool { UIAccessibility.isReduceMotionEnabled }

    /// Il primo `MKMapView` del processo carica MapKit e blocca il main thread (secondi in
    /// debug). Un account nuovo lo paga mentre aspetta il profilo, non entrando nell'app.
    static func prewarm() {
        AppServices.errors.measureSync("map.prewarm", operation: "ui") { _ = MKMapView() }
    }

    func configure() {
        guard !configured else { return }
        configured = true

        mapView.delegate = self
        // Mostra il punto dell'utente: mai nei replay di sessione.
        AppServices.errors.maskInReplays(mapView)
        // Stile sobrio alla Flighty: mappa standard attenuata che segue il tema dell'app,
        // i marker delle rarità restano l'unico colore forte.
        mapView.preferredConfiguration = MKStandardMapConfiguration(elevationStyle: .flat,
                                                                    emphasisStyle: .muted)
        mapView.pointOfInterestFilter = .excludingAll
        mapView.showsUserLocation = true
        // "La mia posizione" e bussola: fermi in alto a destra, sotto la status bar
        // (quelli integrati si spostano col margine del pannello).
        mapView.showsUserTrackingButton = false
        mapView.showsCompass = false
        addTrackingButton()
        mapView.register(SpotPinView.self, forAnnotationViewWithReuseIdentifier: SpotPinView.reuseID)
        mapView.register(SpotClusterView.self, forAnnotationViewWithReuseIdentifier: SpotClusterView.reuseID)
        addTerritoryTap()
        mapView.isRotateEnabled = true
        mapView.isPitchEnabled = true
        mapView.autoresizingMask = [.flexibleWidth, .flexibleHeight]

        mapView.setRegion(
            MKCoordinateRegion(
                center: CLLocationCoordinate2D(latitude: 44.5, longitude: 8.5),
                span: MKCoordinateSpan(latitudeDelta: 22, longitudeDelta: 22)
            ),
            animated: false
        )
    }

    /// Quartieri: solo dopo il login, la lettura vuole un utente.
    func showNeighborhoods(from service: any NeighborhoodService) {
        neighborhoods.service = service
        neighborhoods.update(mapView)
    }

    // MARK: Segnaposto

    /// Allinea la mappa all'elenco di catture: aggiunge, toglie o sostituisce solo i
    /// segnaposto cambiati. La `MKMapView` non viene ricreata né la camera spostata
    /// (salvo la prima inquadratura quando manca la posizione dell'utente).
    func apply(pins newPins: [SpotPin]) {
        pins = newPins
        let incoming = Dictionary(newPins.map { ($0.id, $0) }, uniquingKeysWith: { _, last in last })

        let stale = annotations.filter { incoming[$0.key] != $0.value.pin }
        if !stale.isEmpty {
            if !showsCommunity { mapView.removeAnnotations(Array(stale.values)) }
            for key in stale.keys { annotations[key] = nil }
        }
        let fresh = incoming.values
            .filter { annotations[$0.id] == nil }
            .map { SpotAnnotation(pin: $0) }
        for annotation in fresh { annotations[annotation.pin.id] = annotation }
        if !showsCommunity { mapView.addAnnotations(fresh) }
        updateTerritory()

        // Senza posizione dell'utente (permesso negato) la mappa resterebbe sull'Europa:
        // si inquadrano le catture. Con la posizione ci pensa il primo fix.
        if !framed, !newPins.isEmpty, Self.locationIsUnavailable {
            framed = true
            frameCamera(around: nil)
        }
    }

    /// Dall'elenco della tab Mappa: inquadra le carte sopra il pannello e apre il loro
    /// pannello; se è una sola e il suo segnaposto resta visibile da solo, lo seleziona.
    /// `onlyCloser`: la camera si muove solo se avvicina (tocco sulla mappa, non dall'elenco).
    func focus(on ids: [UUID], onlyCloser: Bool = false) {
        let targets = ids.compactMap { annotations[$0] }
        guard !targets.isEmpty else { return }
        selectingInCode = true
        deselectAll()
        selectingInCode = false
        var rect = MKMapRect.null
        for target in targets {
            rect = rect.union(Self.square(around: target.coordinate, meters: focusMeters))
        }
        if !onlyCloser || isFartherThan(rect) {
            mapView.setVisibleMapRect(rect, edgePadding: framingInsets, animated: !reduceMotion)
        }
        onSelectionChange?(targets.map(\.pin.id))

        guard targets.count == 1, let target = targets.first else { return }
        // Dopo lo spostamento della camera: se è ancora in un gruppo `view(for:)` è nil.
        Task { @MainActor [weak self] in
            try? await Task.sleep(for: .milliseconds(450))
            guard let self, self.mapView.view(for: target) != nil else { return }
            self.selectingInCode = true
            self.mapView.selectAnnotation(target, animated: true)
            self.selectingInCode = false
        }
    }

    // MARK: Community

    /// Passa dai propri spot a quelli della Community e viceversa (stessa mappa, stessa camera).
    func setCommunityMode(_ on: Bool) {
        guard on != showsCommunity else { return }
        deselectAll()
        showsCommunity = on
        let mine = Array(annotations.values), others = Array(communityAnnotations.values)
        mapView.removeAnnotations(on ? mine : others)
        mapView.addAnnotations(on ? others : mine)
        if on {
            if let territoryOverlay { mapView.removeOverlay(territoryOverlay) }
            mapView.addOverlays(hotspotOverlays, level: .aboveRoads)
        } else {
            mapView.removeOverlays(hotspotOverlays)
            if let territoryOverlay { mapView.addOverlay(territoryOverlay, level: .aboveRoads) }
        }
    }

    // MARK: Territorio

    /// Ricalcola le celle esplorate dai segnaposto; l'overlay cambia solo se cambiano le celle.
    private func updateTerritory() {
        var cells: [TerritoryKey: [UUID]] = [:]
        var shapes: [TerritoryKey: MKPolygon] = [:]
        for pin in pins {
            guard let cell = CommunityCell.cell(latitude: pin.latitude, longitude: pin.longitude,
                                                sizeMeters: Self.territoryMeters) else { continue }
            let key = TerritoryKey(latitude: cell.center.latitude, longitude: cell.center.longitude)
            cells[key, default: []].append(pin.id)
            if shapes[key] == nil {
                let (lat, lon) = (cell.center.latitude, cell.center.longitude)
                var corners = [
                    CLLocationCoordinate2D(latitude: lat - cell.halfLat, longitude: lon - cell.halfLon),
                    CLLocationCoordinate2D(latitude: lat - cell.halfLat, longitude: lon + cell.halfLon),
                    CLLocationCoordinate2D(latitude: lat + cell.halfLat, longitude: lon + cell.halfLon),
                    CLLocationCoordinate2D(latitude: lat + cell.halfLat, longitude: lon - cell.halfLon),
                ]
                shapes[key] = MKPolygon(coordinates: &corners, count: corners.count)
            }
        }
        let changed = Set(cells.keys) != Set(territoryCells.keys)
        territoryCells = cells
        guard changed else { return }
        let old = territoryOverlay
        territoryOverlay = shapes.isEmpty ? nil : MKMultiPolygon(Array(shapes.values))
        guard !showsCommunity else { return }
        if let old { mapView.removeOverlay(old) }
        if let territoryOverlay { mapView.addOverlay(territoryOverlay, level: .aboveRoads) }
    }

    /// Tocco sulla mappa: dentro una cella del territorio inquadra le sue carte e apre il pannello.
    private func addTerritoryTap() {
        let tap = UITapGestureRecognizer(target: self, action: #selector(territoryTapped(_:)))
        tap.delegate = self
        // Il doppio tocco resta lo zoom di MapKit.
        for case let double as UITapGestureRecognizer in mapView.subviews.first?.gestureRecognizers ?? []
        where double.numberOfTapsRequired == 2 {
            tap.require(toFail: double)
        }
        mapView.addGestureRecognizer(tap)
    }

    @objc private func territoryTapped(_ tap: UITapGestureRecognizer) {
        // Con uno spot aperto il tocco sulla mappa lo chiude soltanto (ci pensa MapKit).
        guard tap.state == .ended, !showsCommunity, mapView.selectedAnnotations.isEmpty else { return }
        let point = tap.location(in: mapView)
        var hit = mapView.hitTest(point, with: nil)
        while let view = hit, !(view is MKAnnotationView) { hit = view.superview }
        guard hit == nil else { return }
        let coordinate = mapView.convert(point, toCoordinateFrom: mapView)
        guard let cell = CommunityCell.cell(latitude: coordinate.latitude, longitude: coordinate.longitude,
                                            sizeMeters: Self.territoryMeters),
              let ids = territoryCells[TerritoryKey(latitude: cell.center.latitude, longitude: cell.center.longitude)]
        else { return }
        selectionFeedback.selectionChanged()
        focus(on: ids)
    }

    func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer,
                           shouldRecognizeSimultaneouslyWith other: UIGestureRecognizer) -> Bool { true }

    /// Sostituisce le zone calde; `zoneMeters` è il lato della zona (raggio ~0,6 lati).
    func apply(hotspots: [CommunityHotspot], zoneMeters: Double) {
        if showsCommunity { mapView.removeOverlays(hotspotOverlays) }
        let hottest = Double(max(hotspots.map(\.score).max() ?? 1, 1))
        hotspotOverlays = hotspots.map { hotspot in
            let circle = HotspotCircle(
                center: CLLocationCoordinate2D(latitude: hotspot.centerLat, longitude: hotspot.centerLon),
                radius: zoneMeters * 0.6)
            circle.rarity = Rarity(rawValue: hotspot.topRarity) ?? .comune
            circle.intensity = Double(hotspot.score) / hottest
            return circle
        }
        if showsCommunity { mapView.addOverlays(hotspotOverlays, level: .aboveRoads) }
    }

    /// Inquadra una zona calda sopra il pannello.
    func show(hotspot: CommunityHotspot, zoneMeters: Double) {
        let center = CLLocationCoordinate2D(latitude: hotspot.centerLat, longitude: hotspot.centerLon)
        mapView.setVisibleMapRect(Self.square(around: center, meters: zoneMeters * 2),
                                  edgePadding: framingInsets, animated: !reduceMotion)
    }

    /// Allinea gli spot della Community (già filtrati) a quelli sulla mappa.
    func apply(community spots: [CommunitySpot]) {
        let incoming = Dictionary(spots.map { ($0.id, $0) }, uniquingKeysWith: { _, last in last })
        let stale = communityAnnotations.filter { incoming[$0.key] != $0.value.spot }
        if !stale.isEmpty {
            if showsCommunity { mapView.removeAnnotations(Array(stale.values)) }
            for key in stale.keys { communityAnnotations[key] = nil }
        }
        let fresh = incoming.values
            .filter { communityAnnotations[$0.id] == nil }
            .map { CommunityAnnotation(spot: $0) }
        for annotation in fresh { communityAnnotations[annotation.spot.id] = annotation }
        if showsCommunity { mapView.addAnnotations(fresh) }
    }

    /// Toglie la selezione (chiusura del pannello del segnaposto).
    func deselectAll() {
        for annotation in mapView.selectedAnnotations { mapView.deselectAnnotation(annotation, animated: !reduceMotion) }
    }

    private static var locationIsUnavailable: Bool {
        switch CLLocationManager().authorizationStatus {
        case .denied, .restricted: true
        default: false
        }
    }

    // MARK: Inquadratura

    /// Quadrato di `meters` di lato centrato su una coordinata.
    private static func square(around coordinate: CLLocationCoordinate2D, meters: CLLocationDistance) -> MKMapRect {
        let center = MKMapPoint(coordinate)
        let side = meters * MKMapPointsPerMeterAtLatitude(coordinate.latitude)
        return MKMapRect(x: center.x - side / 2, y: center.y - side / 2, width: side, height: side)
    }

    /// Inquadra l'utente (se c'è) e le sue catture vicine; senza utente, tutte le catture.
    /// Il fondo è lasciato libero per il pannello in posizione media, così l'utente
    /// cade a metà della fascia di mappa visibile e non dietro la card.
    private func frameCamera(around user: CLLocation?) {
        var rect = MKMapRect.null
        if let user {
            rect = Self.square(around: user.coordinate, meters: minFrameMeters)
            for pin in pins {
                let distance = CLLocation(latitude: pin.latitude, longitude: pin.longitude).distance(from: user)
                guard distance <= framingRadius else { continue }
                rect = rect.union(Self.square(around: pin.coordinate, meters: minFrameMeters / 2))
            }
        } else {
            for pin in pins {
                rect = rect.union(Self.square(around: pin.coordinate, meters: minFrameMeters / 2))
            }
        }
        guard !rect.isNull else { return }
        mapView.setVisibleMapRect(rect, edgePadding: framingInsets, animated: !reduceMotion)
    }

    /// Margini dell'inquadratura: il fondo resta libero per il pannello (al massimo a metà).
    private var framingInsets: UIEdgeInsets {
        UIEdgeInsets(top: mapView.safeAreaInsets.top + CSSpace.xl,
                     left: CSSpace.lg + CSSpace.xs,
                     bottom: framingBottom(min(panelCover, mapView.bounds.height * framingMaxFraction)),
                     right: CSSpace.lg + CSSpace.xs)
    }

    /// MapKit inquadra già dentro area sicura + margine (`updateMargins`): qui va solo la parte
    /// in più, se no il pannello conta due volte e il punto finisce in alto.
    private func framingBottom(_ cover: CGFloat) -> CGFloat {
        max(0, cover + CSSpace.lg - mapView.safeAreaInsets.bottom - max(0, appliedBottomMargin))
    }

    /// `MKUserTrackingButton` in un cerchio di vetro nativo in alto a destra; sotto, la bussola
    /// (compare solo se la mappa è ruotata).
    private func addTrackingButton() {
        let glass = UIVisualEffectView(effect: {
            let effect = UIGlassEffect(style: .regular)
            effect.isInteractive = true
            return effect
        }())
        glass.cornerConfiguration = .capsule()
        let button = MKUserTrackingButton(mapView: mapView)
        button.tintColor = UIColor(CSColor.ink)
        let compass = MKCompassButton(mapView: mapView)
        compass.compassVisibility = .adaptive
        for view in [glass, button, compass] as [UIView] { view.translatesAutoresizingMaskIntoConstraints = false }
        glass.contentView.addSubview(button)
        mapView.addSubview(glass)
        mapView.addSubview(compass)
        NSLayoutConstraint.activate([
            glass.topAnchor.constraint(equalTo: mapView.safeAreaLayoutGuide.topAnchor, constant: CSSpace.xs),
            glass.trailingAnchor.constraint(equalTo: mapView.safeAreaLayoutGuide.trailingAnchor, constant: -CSSpace.lg),
            compass.topAnchor.constraint(equalTo: glass.bottomAnchor, constant: CSSpace.sm),
            compass.centerXAnchor.constraint(equalTo: glass.centerXAnchor),
            glass.widthAnchor.constraint(equalToConstant: CSSize.minTap),
            glass.heightAnchor.constraint(equalToConstant: CSSize.minTap),
            button.centerXAnchor.constraint(equalTo: glass.contentView.centerXAnchor),
            button.centerYAnchor.constraint(equalTo: glass.contentView.centerYAnchor),
            button.widthAnchor.constraint(equalToConstant: CSSize.minTap),
            button.heightAnchor.constraint(equalToConstant: CSSize.minTap),
        ])
    }

    // MARK: Pannello

    /// Il guscio dice a che altezza è il pannello (al cambio di detent, non a ogni frame
    /// del trascinamento: margini che cambiano mentre la mappa segue l'utente la fanno tremare).
    func setPanel(_ size: PanelSize) {
        panel = size
    }

    /// Altezza coperta dal pannello, limitata: sopra resta sempre una fascia di mappa.
    private var panelCover: CGFloat {
        let height = mapView.bounds.height
        let raw: CGFloat = switch panel {
        case .height(let points): points
        case .fraction(let fraction): height * fraction
        case .full: height
        }
        return max(0, min(raw, height - mapView.safeAreaInsets.top - minVisibleMap))
    }

    /// Fascia in basso fuori dall'area utile di MapKit: sempre quella del pannello piccolo, così
    /// logo e Legal di Apple stanno fissi in basso a sinistra (decisione utente 2026-12-19) e
    /// "La mia posizione" centra il puntino sopra il pannello piccolo.
    private var marginCover: CGFloat { RootShellView.smallHeight }

    /// Il margine parte dall'area sicura, che quindi si toglie.
    func updateMargins() {
        guard mapView.bounds.height > 0 else { return }
        let bottom = max(0, marginCover - mapView.safeAreaInsets.bottom)
        guard abs(appliedBottomMargin - bottom) > 0.5 else { return }
        appliedBottomMargin = bottom
        mapView.layoutMargins.bottom = bottom
    }

    /// "Vai alla mia posizione" dagli stati vuoti: inquadra l'utente sopra il pannello.
    var hasUserLocation: Bool { mapView.userLocation.location != nil }

    func centerOnUser() {
        guard let location = mapView.userLocation.location else { return }
        mapView.setVisibleMapRect(Self.square(around: location.coordinate, meters: minFrameMeters / 2),
                                  edgePadding: framingInsets, animated: !reduceMotion)
    }

    /// Sposta la mappa nel container indicato (un solo genitore alla volta).
    /// Non tocca la regione: stessa istanza, stessa camera.
    func attach(to container: UIView) {
        configure()
        guard mapView.superview !== container else { return }
        mapView.removeFromSuperview()
        mapView.frame = container.bounds
        container.insertSubview(mapView, at: 0)
    }

    // MARK: MKMapViewDelegate

    func mapView(_ mapView: MKMapView, didUpdate userLocation: MKUserLocation) {
        guard !followedUser, let location = userLocation.location,
              location.horizontalAccuracy >= 0 else { return }
        followedUser = true
        framed = true
        frameCamera(around: location)
    }

    func mapView(_ mapView: MKMapView, regionWillChangeAnimated animated: Bool) {
        // Un gesto in corso lascia i recognizer interni della mappa in `began`/`ended`.
        userIsMoving = mapView.subviews.first?.gestureRecognizers?.contains {
            $0.state == .began || $0.state == .ended
        } ?? false
    }

    func mapView(_ mapView: MKMapView, regionDidChangeAnimated animated: Bool) {
        onRegionChange?(mapView.region)
        neighborhoods.update(mapView)
        guard userIsMoving else { return }
        userIsMoving = false
        let now = ContinuousClock.now
        if let last = lastInteractionReport, now - last < interactionReportInterval { return }
        lastInteractionReport = now
        AppServices.errors.metric(count: "map.interaction")
    }

    func mapView(_ mapView: MKMapView, rendererFor overlay: MKOverlay) -> MKOverlayRenderer {
        if let areas = overlay as? NeighborhoodsOverlay { return NeighborhoodLayer.renderer(for: areas) }
        if let territory = overlay as? MKMultiPolygon {
            // Celle piatte e neutre (nero su mappa chiara, bianco su scura), mai l'accento:
            // sulla mappa il colore è solo quello delle rarità.
            let renderer = MKMultiPolygonRenderer(multiPolygon: territory)
            let ink = UIColor(CSColor.ink)
            renderer.fillColor = ink.withAlphaComponent(0.12)
            renderer.strokeColor = ink.withAlphaComponent(0.35)
            renderer.lineWidth = 1
            return renderer
        }
        guard let circle = overlay as? HotspotCircle else { return MKOverlayRenderer(overlay: overlay) }
        let renderer = MKCircleRenderer(circle: circle)
        let color = UIColor(circle.rarity.color)
        // Velo piatto, niente sfumature né aloni: più pieno dove la zona è più calda.
        renderer.fillColor = color.withAlphaComponent(0.08 + 0.17 * circle.intensity)
        renderer.strokeColor = color.withAlphaComponent(0.7)
        renderer.lineWidth = 1.5
        return renderer
    }

    func mapView(_ mapView: MKMapView, viewFor annotation: MKAnnotation) -> MKAnnotationView? {
        if let cluster = annotation as? MKClusterAnnotation {
            let view = mapView.dequeueReusableAnnotationView(withIdentifier: SpotClusterView.reuseID, for: cluster)
            (view as? SpotClusterView)?.configure(with: cluster)
            return view
        }
        if let community = annotation as? CommunityAnnotation {
            let view = mapView.dequeueReusableAnnotationView(withIdentifier: SpotPinView.reuseID, for: community)
            view.clusteringIdentifier = Self.clusterID
            (view as? SpotPinView)?.configure(with: community)
            return view
        }
        guard let spot = annotation as? SpotAnnotation,
              let view = mapView.dequeueReusableAnnotationView(withIdentifier: SpotPinView.reuseID,
                                                               for: spot) as? SpotPinView else { return nil }
        let id = spot.pin.id
        let cached = thumbnails.cached(id)
        view.clusteringIdentifier = Self.clusterID
        view.configure(with: spot.pin, image: cached)
        // Miniatura decodificata fuori dal main; la view può essere già stata riusata.
        if cached == nil, let modelContainer {
            Task { @MainActor [weak view, thumbnails] in
                let image = await thumbnails.load(id, from: modelContainer)
                guard let view, view.pinID == id, let image else { return }
                view.show(image)
            }
        }
        return view
    }

    func mapView(_ mapView: MKMapView, didSelect view: MKAnnotationView) {
        let members = (view.annotation as? MKClusterAnnotation)?.memberAnnotations ?? [view.annotation].compactMap { $0 }
        let community = members.compactMap { ($0 as? CommunityAnnotation)?.spot }
        if !community.isEmpty {
            selectionFeedback.selectionChanged()
            if let single = view.annotation as? CommunityAnnotation { zoom(to: single.coordinate) }
            onCommunitySelection?(community)
            return
        }
        let ids: [UUID]
        switch view.annotation {
        case let spot as SpotAnnotation:
            ids = [spot.pin.id]
        case let cluster as MKClusterAnnotation:
            ids = cluster.memberAnnotations.compactMap { ($0 as? SpotAnnotation)?.pin.id }
        default:
            return
        }
        guard !ids.isEmpty, !selectingInCode else { return }
        selectionFeedback.selectionChanged()
        if let spot = view.annotation as? SpotAnnotation {
            zoom(to: spot.coordinate)
            onSelectionChange?(ids)
        } else {
            // Gruppo: zoom sulle sue foto (si divide se sono lontane) e pannello del gruppo.
            // Dopo il callback: `focus` deseleziona, e MapKit sta ancora selezionando.
            Task { @MainActor [weak self] in self?.focus(on: ids, onlyCloser: true) }
        }
    }

    /// Segnaposto toccato: zoom fino a ~250 m col pin al centro della mappa sopra il pannello.
    /// Se sei già più vicino la scala resta quella, il pin si centra soltanto.
    private func zoom(to coordinate: CLLocationCoordinate2D) {
        // Il pannello dello spot si apre sempre a metà: si inquadra per quello.
        var insets = framingInsets
        insets.bottom = framingBottom(mapView.bounds.height * framingMaxFraction)
        var rect = Self.square(around: coordinate, meters: pinZoomMeters)
        let fitted = mapView.mapRectThatFits(rect, edgePadding: insets)
        let current = mapView.visibleMapRect.size.width
        if current < fitted.size.width {
            let side = rect.size.width * current / fitted.size.width
            let center = MKMapPoint(coordinate)
            rect = MKMapRect(x: center.x - side / 2, y: center.y - side / 2, width: side, height: side)
        }
        mapView.setVisibleMapRect(rect, edgePadding: insets, animated: !reduceMotion)
    }

    /// La vista attuale è più larga di come sarebbe inquadrando `rect` (margini del pannello compresi).
    private func isFartherThan(_ rect: MKMapRect) -> Bool {
        let fitted = mapView.mapRectThatFits(rect, edgePadding: framingInsets)
        return mapView.visibleMapRect.size.width > fitted.size.width * 1.1
    }

    func mapView(_ mapView: MKMapView, didDeselect view: MKAnnotationView) {
        guard !selectingInCode else { return }
        // Passando da un segnaposto a un altro MapKit deseleziona e poi seleziona: si
        // guarda lo stato un attimo dopo, e si chiude solo se non c'è più nulla di selezionato.
        Task { @MainActor [weak self] in
            guard let self, self.mapView.selectedAnnotations.isEmpty else { return }
            self.onSelectionChange?([])
            self.onCommunitySelection?([])
        }
    }
}

/// Centro di una cella del territorio (deterministico: stessi valori per la stessa cella).
struct TerritoryKey: Hashable {
    let latitude: Double
    let longitude: Double
}

/// Cerchio di una zona calda: porta al renderer la rarità più alta e quanto è calda.
final class HotspotCircle: MKCircle {
    var rarity: Rarity = .comune
    /// 0…1 rispetto alla zona più calda caricata.
    var intensity: Double = 0
}

/// Container UIKit semplice: ospita la mappa condivisa quando la sua tab è attiva.
final class MapContainerView: UIView {
    let host: MapHost
    var isActive = false

    init(host: MapHost) {
        self.host = host
        super.init(frame: .zero)
        backgroundColor = .systemBackground
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) non supportato") }

    override func didMoveToWindow() {
        super.didMoveToWindow()
        if window != nil, isActive { host.attach(to: self) }
    }

    /// Dimensioni o area sicura nuove: il margine del pannello va ricalcolato.
    override func layoutSubviews() {
        super.layoutSubviews()
        host.updateMargins()
    }
}

/// Segnaposto della mappa dentro una tab: se `isActive` la mappa condivisa si
/// aggancia a questo container. Le altre tab restano vuote finché non diventano attive.
struct MapSlot: UIViewRepresentable {
    let host: MapHost
    let isActive: Bool

    func makeUIView(context: Context) -> MapContainerView {
        let container = MapContainerView(host: host)
        container.isActive = isActive
        if isActive { host.attach(to: container) }
        return container
    }

    func updateUIView(_ container: MapContainerView, context: Context) {
        container.isActive = isActive
        if isActive { host.attach(to: container) }
    }
}
