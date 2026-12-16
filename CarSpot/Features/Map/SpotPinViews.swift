import SwiftUI
import SwiftData
import MapKit
import ImageIO

// MARK: - Miniature

/// Miniature tonde dei segnaposto: la foto già anonimizzata della carta, decodificata
/// piccola fuori dal main actor e tenuta in cache. La condividono mappa ed elenco della
/// tab Mappa, così una foto si decodifica una volta sola.
@MainActor
final class PinThumbnails {
    /// Lato lungo in pixel: il lato corto (4:3) riempie il cerchio da 44 pt a 3x.
    private static let pixels = 180
    /// ~100 KB l'una: al massimo ~25 MB, e iOS svuota la cache sotto pressione.
    private let cache: NSCache<NSUUID, UIImage> = {
        let cache = NSCache<NSUUID, UIImage>()
        cache.countLimit = 250
        return cache
    }()
    /// Carte senza foto: non si rilegge il database a ogni riuso della view.
    private var missing: Set<UUID> = []
    private var inFlight: [UUID: Task<PinImage?, Never>] = [:]

    func cached(_ id: UUID) -> UIImage? { cache.object(forKey: id as NSUUID) }

    func load(_ id: UUID, from container: ModelContainer) async -> UIImage? {
        if let image = cached(id) { return image }
        guard !missing.contains(id) else { return nil }
        let task = inFlight[id] ?? Task { await decodePinThumbnail(id: id, container: container, pixels: Self.pixels) }
        inFlight[id] = task
        let result = await task.value
        inFlight[id] = nil
        guard let result else {
            missing.insert(id)
            return nil
        }
        let image = UIImage(cgImage: result.cgImage)
        cache.setObject(image, forKey: id as NSUUID)
        return image
    }
}

/// Immagine decodificata, passabile tra isolation.
private struct PinImage: @unchecked Sendable {
    let cgImage: CGImage
}

/// Legge la sola foto della carta con un contesto proprio e la riduce con ImageIO,
/// tutto fuori dal main actor.
@concurrent
private func decodePinThumbnail(id: UUID, container: ModelContainer, pixels: Int) async -> PinImage? {
    let context = ModelContext(container)
    var descriptor = FetchDescriptor<StoredCard>(predicate: #Predicate { $0.id == id })
    descriptor.fetchLimit = 1
    guard let data = try? context.fetch(descriptor).first?.photo,
          let source = CGImageSourceCreateWithData(data as CFData, nil) else { return nil }
    let options: [CFString: Any] = [
        kCGImageSourceCreateThumbnailFromImageAlways: true,
        kCGImageSourceCreateThumbnailWithTransform: true,
        kCGImageSourceThumbnailMaxPixelSize: pixels,
    ]
    guard let cg = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary) else { return nil }
    return PinImage(cgImage: cg)
}

// MARK: - Segnaposto sulla mappa

/// Misure dei segnaposto (fisse come quelle di Mappe: la mappa non segue Dynamic Type).
private enum PinMetrics {
    static let side: CGFloat = 44
    static let clusterSide: CGFloat = 46
    /// Anello del colore di rarità.
    static let ring: CGFloat = 3
    /// Filo del colore del pannello che stacca il segnaposto dalla mappa (chiara o scura).
    static let rim: CGFloat = 1.5
    static let selectedScale: CGFloat = 1.2

    /// Cerchio esterno col filo, ombra neutra leggera (niente alone colorato).
    @MainActor
    static func styleOuter(_ view: UIView, side: CGFloat) {
        view.frame = CGRect(x: 0, y: 0, width: side, height: side)
        view.backgroundColor = UIColor(CSColor.panel)
        view.layer.cornerRadius = side / 2
        view.layer.shadowColor = UIColor.black.cgColor
        view.layer.shadowOpacity = 0.25
        view.layer.shadowRadius = 3
        view.layer.shadowOffset = CGSize(width: 0, height: 1)
        view.layer.shadowPath = UIBezierPath(ovalIn: view.bounds).cgPath
    }

    /// Vista circolare inserita di `inset` dentro `parent`.
    @MainActor
    static func circle(in parent: UIView, inset: CGFloat) -> UIView {
        let view = UIView(frame: parent.bounds.insetBy(dx: inset, dy: inset))
        view.layer.cornerRadius = view.bounds.width / 2
        view.clipsToBounds = true
        parent.addSubview(view)
        return view
    }
}

/// Segnaposto tondo: la foto della carta ritagliata nel cerchio con l'anello del colore
/// di rarità. Senza foto, la sagoma dell'auto. Selezionato si ingrandisce appena.
final class SpotPinView: MKAnnotationView {
    static let reuseID = "spotPin"

    private var ringView = UIView()
    private let photoView = UIImageView()
    private let glyphView = UIImageView(image: UIImage(systemName: "car.fill"))
    /// Carta mostrata ora: una miniatura arrivata tardi non finisce su una view riusata.
    private(set) var pinID: UUID?

    override init(annotation: MKAnnotation?, reuseIdentifier: String?) {
        super.init(annotation: annotation, reuseIdentifier: reuseIdentifier)
        PinMetrics.styleOuter(self, side: PinMetrics.side)
        ringView = PinMetrics.circle(in: self, inset: PinMetrics.rim)
        let photoHolder = PinMetrics.circle(in: ringView, inset: PinMetrics.ring)
        photoHolder.backgroundColor = UIColor(CSColor.nested)
        for view in [glyphView, photoView] {
            view.frame = photoHolder.bounds
            photoHolder.addSubview(view)
        }
        photoView.contentMode = .scaleAspectFill
        glyphView.contentMode = .center
        glyphView.preferredSymbolConfiguration = UIImage.SymbolConfiguration(pointSize: 15, weight: .semibold)
        glyphView.tintColor = UIColor(CSColor.inkSecondary)

        collisionMode = .circle
        displayPriority = .required
        // Fumetto di sistema al tocco: marca e modello, rarità e zona, mentre si apre la carta.
        canShowCallout = true
        isAccessibilityElement = true
        accessibilityTraits = .button
        accessibilityHint = String(localized: "Apre la carta")
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) non supportato") }

    func configure(with pin: SpotPin, image: UIImage?) {
        configure(id: pin.id, rarity: pin.rarity, label: pin.accessibilityLabel, image: image)
    }

    /// Spot della Community: niente foto (restano private), solo la sagoma.
    func configure(with community: CommunityAnnotation) {
        configure(id: community.spot.id, rarity: community.rarity, label: community.spokenLabel, image: nil)
    }

    private func configure(id: UUID, rarity: Rarity, label: String, image: UIImage?) {
        pinID = id
        ringView.backgroundColor = UIColor(rarity.color)
        glyphView.tintColor = UIColor(rarity.inkColor)
        show(image)
        accessibilityLabel = label
    }

    func show(_ image: UIImage?) {
        photoView.image = image
        glyphView.isHidden = image != nil
    }

    override func prepareForReuse() {
        super.prepareForReuse()
        pinID = nil
        show(nil)
        transform = .identity
    }

    override func setSelected(_ selected: Bool, animated: Bool) {
        super.setSelected(selected, animated: animated)
        let target: CGAffineTransform = selected
            ? CGAffineTransform(scaleX: PinMetrics.selectedScale, y: PinMetrics.selectedScale) : .identity
        guard animated, !UIAccessibility.isReduceMotionEnabled else {
            transform = target
            return
        }
        UIView.animate(springDuration: 0.25, bounce: 0) { self.transform = target }
    }
}

/// Gruppo di segnaposto vicini: il numero di carte, con l'anello del colore della più rara.
final class SpotClusterView: MKAnnotationView {
    static let reuseID = "spotCluster"

    private var ringView = UIView()
    private let countLabel = UILabel()

    override init(annotation: MKAnnotation?, reuseIdentifier: String?) {
        super.init(annotation: annotation, reuseIdentifier: reuseIdentifier)
        PinMetrics.styleOuter(self, side: PinMetrics.clusterSide)
        ringView = PinMetrics.circle(in: self, inset: PinMetrics.rim)
        let fill = PinMetrics.circle(in: ringView, inset: PinMetrics.ring)
        fill.backgroundColor = UIColor(CSColor.hero)
        countLabel.frame = fill.bounds.insetBy(dx: CSSpace.xxs, dy: 0)
        fill.addSubview(countLabel)
        let base = UIFont.monospacedDigitSystemFont(ofSize: 15, weight: .bold)
        countLabel.font = base.fontDescriptor.withDesign(.rounded).map { UIFont(descriptor: $0, size: 15) } ?? base
        countLabel.textColor = UIColor(CSColor.ink)
        countLabel.textAlignment = .center
        countLabel.adjustsFontSizeToFitWidth = true
        countLabel.minimumScaleFactor = 0.6

        collisionMode = .circle
        displayPriority = .defaultHigh
        canShowCallout = false
        isAccessibilityElement = true
        accessibilityTraits = .button
        accessibilityHint = String(localized: "Apre l'elenco delle carte")
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) non supportato") }

    /// MapKit può riusare la vista quando cambiano i membri del gruppo senza passare da `viewFor`.
    override func prepareForDisplay() {
        super.prepareForDisplay()
        if let cluster = annotation as? MKClusterAnnotation { configure(with: cluster) }
    }

    func configure(with cluster: MKClusterAnnotation) {
        let rarities = cluster.memberAnnotations.compactMap { ($0 as? any RarityAnnotation)?.rarity }
        let rarest = Rarity.rarest(of: rarities) ?? .comune
        ringView.backgroundColor = UIColor(rarest.color)
        countLabel.text = rarities.count.formatted(.number.locale(.app))
        accessibilityLabel = String(localized: "Gruppo di \(rarities.count) carte, la più rara è \(rarest.localizedName)")
    }
}

extension Rarity {
    /// Posizione nella scala (Comune 0 … Leggendaria 3).
    var rank: Int { Rarity.allCases.firstIndex(of: self) ?? 0 }

    static func rarest(of rarities: some Sequence<Rarity>) -> Rarity? {
        rarities.max { $0.rank < $1.rank }
    }
}

// MARK: - Miniatura nelle righe (SwiftUI)

/// Stessa resa del segnaposto per le righe della tab Mappa: foto nel cerchio, anello di rarità.
struct PinThumbnail: View {
    let id: UUID
    let rarity: Rarity
    /// `nil` = niente foto (spot della Community): solo la sagoma.
    let thumbnails: PinThumbnails?

    @Environment(\.modelContext) private var modelContext
    @ScaledMetric private var side: CGFloat
    @State private var image: UIImage?

    init(id: UUID, rarity: Rarity, thumbnails: PinThumbnails?, side: CGFloat = 44) {
        self.id = id
        self.rarity = rarity
        self.thumbnails = thumbnails
        _side = ScaledMetric(wrappedValue: side, relativeTo: .body)
        _image = State(initialValue: thumbnails?.cached(id))
    }

    var body: some View {
        ZStack {
            Circle().fill(CSColor.nested)
            if let image {
                Image(uiImage: image).resizable().scaledToFill()
            } else {
                Image(systemName: "car.fill")
                    .font(CSFont.caption(13))
                    .foregroundStyle(thumbnails == nil ? rarity.inkColor : CSColor.inkSecondary)
            }
        }
        .clipShape(.circle)
        .padding(PinMetrics.ring)
        .background(Circle().fill(rarity.color))
        .frame(width: side, height: side)
        .accessibilityHidden(true)
        .task(id: id) {
            guard image == nil, let thumbnails else { return }
            image = await thumbnails.load(id, from: modelContext.container)
        }
    }
}
