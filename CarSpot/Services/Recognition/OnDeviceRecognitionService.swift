import Accelerate
import CoreML
import Foundation
import ImageIO
import os

private let log = Logger(subsystem: "com.carspot.andrea.app", category: "recognition")

/// Riconoscimento sul telefono, senza rete: l'encoder immagine SigLIP2 (Core ML, `CarEncoder`)
/// trasforma la foto in un vettore che si confronta con i vettori di testo dei modelli del
/// catalogo (`car-embeddings.f16` + `car-labels.json`). File generati da
/// `tools/recognition-trial` (`convert_coreml.py`, `catalog_embeddings.py export-app`).
actor OnDeviceRecognitionService: RecognitionService {

    /// L'encoder è gitignorato (93 MB): senza, `AppConfig` ripiega sul mock.
    static var isAvailable: Bool { Bundle.main.url(forResource: "CarEncoder", withExtension: "mlmodelc") != nil }

    /// Encoder + quantizzazione: va cambiato quando si rigenera `CarEncoder` (la versione del
    /// catalogo si aggiunge da `car-labels.json`).
    static let encoderVersion = "siglip2b-pal8"
    /// Candidati mostrati; la classifica per le metriche arriva fino a `rankingDepth`.
    static let shownCandidates = 3
    static let rankingDepth = 50

    private var loaded: (model: MLModel, ranker: CarRanker)?

    func recognize(imageData: Data) async throws -> RecognitionResult {
        var timings: [String: Double] = [:]
        var t = ContinuousClock.now
        let cold = loaded == nil
        let (model, ranker) = try load()
        if cold { timings["load"] = Self.ms(since: t) }

        t = .now
        let input = try MLDictionaryFeatureProvider(dictionary: ["pixel_values": try Self.pixels(from: imageData)])
        timings["preprocess"] = Self.ms(since: t)

        t = .now
        let output = try Self.predict(model, input)
        guard let array = output.featureValue(for: "image_embeds")?.multiArrayValue else {
            throw RecognitionError.modelUnavailable
        }
        timings["encode"] = Self.ms(since: t)

        t = .now
        let embedding = (0..<array.count).map { array[$0].floatValue }
        // Prima di proporre auto: nella foto ce n'è una? (scrivania, persone, cibo… → no)
        let carProbability = ranker.carProbability(embedding: embedding)
        if let p = carProbability, p < ranker.carThreshold {
            log.info("On-device: nessuna auto (p \(p))")
            AppServices.errors.metric(count: "recognition.no_car")
            throw RecognitionError.noMatch
        }
        let ranked = ranker.rank(embedding: embedding, limit: Self.rankingDepth)
        timings["rank"] = Self.ms(since: t)
        guard !ranked.isEmpty else { throw RecognitionError.noMatch }

        let candidates = Array(ranked.prefix(Self.shownCandidates))
        log.info("On-device: \(candidates.map { "\($0.title) \($0.confidencePercent)%" }.joined(separator: " · ")) · colore \(candidates.first?.colorName ?? "-")")
        let norm = sqrt(vDSP.sumOfSquares(embedding))
        return RecognitionResult(
            candidates: candidates, engine: .onDevice, version: ranker.version,
            ranking: ranked.compactMap(\.catalogModelId),
            familyRank: ranker.familyRanks(of: ranked.compactMap(\.catalogModelId)),
            embedding: norm > 0 ? vDSP.divide(embedding, norm) : nil,
            timings: timings, carProbability: carProbability.map(Double.init))
    }

    private static func ms(since start: ContinuousClock.Instant) -> Double {
        let d = ContinuousClock.now - start
        return Double(d.components.seconds) * 1_000 + Double(d.components.attoseconds) / 1e15
    }

    /// Versione sincrona: `MLModel` non è Sendable (quella async lo farebbe uscire dall'actor),
    /// e l'actor gira già fuori dal main thread.
    private static func predict(_ model: MLModel, _ input: MLFeatureProvider) throws -> MLFeatureProvider {
        try model.prediction(from: input)
    }

    /// Caricamento pigro alla prima foto (modello ~1 s, vettori ~12 MB).
    private func load() throws -> (MLModel, CarRanker) {
        if let loaded { return loaded }
        guard let modelURL = Bundle.main.url(forResource: "CarEncoder", withExtension: "mlmodelc"),
              let vectors = Bundle.main.url(forResource: "car-embeddings", withExtension: "f16"),
              let labels = Bundle.main.url(forResource: "car-labels", withExtension: "json") else {
            log.error("Risorse del riconoscimento mancanti nel bundle")
            throw RecognitionError.modelUnavailable
        }
        let start = ContinuousClock.now
        let config = MLModelConfiguration()
        config.computeUnits = .all
        let model = try MLModel(contentsOf: modelURL, configuration: config)
        let colors = Bundle.main.url(forResource: "car-colors", withExtension: "f16").flatMap { try? Data(contentsOf: $0) }
        let gate = Bundle.main.url(forResource: "car-gate", withExtension: "f16").flatMap { try? Data(contentsOf: $0) }
        let ranker: CarRanker
        do {
            ranker = try CarRanker(labels: Data(contentsOf: labels), vectors: Data(contentsOf: vectors),
                                   colors: colors, gate: gate)
        } catch {
            log.error("Vettori del catalogo non leggibili o non coerenti")
            throw RecognitionError.modelUnavailable
        }
        loaded = (model, ranker)
        log.info("On-device pronto: \(ranker.labels.models.count) modelli in \(start.duration(to: .now))")
        return (model, ranker)
    }

    static let side = 256

    /// Come il processor di SigLIP2: RGB 256×256 senza crop, poi (x/255 − 0,5)/0,5, layout (1, 3, H, W).
    /// La miniatura di ImageIO applica già l'orientamento EXIF.
    static func pixels(from data: Data) throws -> MLMultiArray {
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: side * 2
        ]
        guard let source = CGImageSourceCreateWithData(data as CFData, nil),
              let image = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary),
              let context = CGContext(data: nil, width: side, height: side, bitsPerComponent: 8,
                                      bytesPerRow: side * 4, space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                      bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue) else {
            throw RecognitionError.noMatch
        }
        // Miniatura 512 + .high: la combinazione più vicina al bilineare di PIL (coseno ≥ 0,986).
        context.interpolationQuality = .high
        context.draw(image, in: CGRect(x: 0, y: 0, width: side, height: side))
        guard let raw = context.data else { throw RecognitionError.noMatch }

        let plane = side * side
        let array = try MLMultiArray(shape: [1, 3, NSNumber(value: side), NSNumber(value: side)], dataType: .float32)
        let rgba = raw.bindMemory(to: UInt8.self, capacity: plane * 4)
        let out = array.dataPointer.bindMemory(to: Float.self, capacity: plane * 3)
        for i in 0..<plane {
            out[i] = Float(rgba[i * 4]) / 127.5 - 1
            out[plane + i] = Float(rgba[i * 4 + 1]) / 127.5 - 1
            out[2 * plane + i] = Float(rgba[i * 4 + 2]) / 127.5 - 1
        }
        return array
    }
}

/// Classifica un vettore immagine contro i modelli del catalogo. Separato dall'encoder per i test.
struct CarRanker: Sendable {

    struct Labels: Decodable, Sendable {
        let catalogVersion: Int?
        let dim: Int
        let logitScale: Float
        /// Peso di log(1 + popolarità): favorisce le auto comuni senza escludere le rare.
        let popularityWeight: Float
        /// Nomi dei colori (chiavi italiane del catalogo stringhe), stesso ordine di `car-colors.f16`.
        let colors: [String]?
        /// Controllo "c'è un'auto?" (`car-gate.f16`): le prime `positives` frasi sono con auto.
        let gate: Gate?
        let models: [Entry]
    }

    struct Gate: Decodable, Sendable {
        let count: Int
        let positives: Int
        /// Sotto questa probabilità di "auto" la foto si rifiuta (misurata, vedi catalog_embeddings.py).
        let threshold: Float
    }

    struct Entry: Decodable, Sendable {
        let id: String
        let make: String
        let model: String
        /// Indice del modello "capofamiglia": il catalogo divide le generazioni ("A5", "A5 8T").
        let family: Int
        let popularity: Int
        let yearStart: Int?
        let yearEnd: Int?
    }

    let labels: Labels
    /// Matrice row-major `count × dim`, righe L2-normalizzate.
    private let matrix: [Float]
    private let prior: [Float]
    /// Vettori di testo dei colori (`colors.count × dim`); vuoto se il file manca.
    private let colorMatrix: [Float]
    /// Vettori delle frasi del controllo "c'è un'auto?"; vuoto se il file manca (nessun controllo).
    private let gateMatrix: [Float]

    init(labels: Data, vectors: Data, colors: Data? = nil, gate: Data? = nil) throws {
        let decoded = try JSONDecoder().decode(Labels.self, from: labels)
        let count = decoded.models.count
        guard vectors.count == count * decoded.dim * MemoryLayout<Float16>.size else {
            throw RecognitionError.modelUnavailable
        }
        self.labels = decoded
        self.matrix = vectors.withUnsafeBytes { Array($0.bindMemory(to: Float16.self)).map(Float.init) }
        self.prior = decoded.models.map { decoded.popularityWeight * log1p(Float($0.popularity)) }
        let colorCount = decoded.colors?.count ?? 0
        if let colors, colors.count == colorCount * decoded.dim * MemoryLayout<Float16>.size {
            self.colorMatrix = colors.withUnsafeBytes { Array($0.bindMemory(to: Float16.self)).map(Float.init) }
        } else {
            self.colorMatrix = []
        }
        if let gate, let g = decoded.gate, g.positives > 0, g.positives < g.count,
           gate.count == g.count * decoded.dim * MemoryLayout<Float16>.size {
            self.gateMatrix = gate.withUnsafeBytes { Array($0.bindMemory(to: Float16.self)).map(Float.init) }
        } else {
            self.gateMatrix = []
        }
    }

    var carThreshold: Float { labels.gate?.threshold ?? 0 }

    /// Probabilità (0…1) che nella foto ci sia un'auto: softmax fra le frasi con e senza auto.
    /// nil se il controllo non è disponibile (si propongono comunque le auto).
    func carProbability(embedding: [Float]) -> Float? {
        guard let g = labels.gate, !gateMatrix.isEmpty, embedding.count == labels.dim else { return nil }
        let norm = sqrt(vDSP.sumOfSquares(embedding))
        guard norm > 0 else { return nil }
        let e = vDSP.divide(embedding, norm)
        var cos = [Float](repeating: 0, count: g.count)
        vDSP_mmul(gateMatrix, 1, e, 1, &cos, 1, vDSP_Length(g.count), 1, vDSP_Length(labels.dim))
        let logits = vDSP.multiply(labels.logitScale, cos)
        let top = vDSP.maximum(logits)
        let exp = logits.map { Foundation.exp($0 - top) }
        return vDSP.sum(exp[..<g.positives]) / vDSP.sum(exp)
    }

    /// Posto in classifica per ogni modello delle famiglie dei rappresentanti dati (in ordine).
    func familyRanks(of representatives: [String]) -> [String: Int] {
        var rankOfFamily: [Int: Int] = [:]
        for (i, id) in representatives.enumerated() {
            if let family = labels.models.first(where: { $0.id == id })?.family { rankOfFamily[family] = i + 1 }
        }
        var out: [String: Int] = [:]
        for entry in labels.models {
            if let rank = rankOfFamily[entry.family] { out[entry.id] = rank }
        }
        return out
    }

    /// Encoder + versione del catalogo dei vettori (es. "siglip2b-pal8/cat1").
    var version: String {
        "\(OnDeviceRecognitionService.encoderVersion)/cat\(labels.catalogVersion ?? 0)"
    }

    /// Colore della carrozzeria: il nome col vettore più vicino alla foto.
    func color(embedding e: [Float]) -> String? {
        guard let names = labels.colors, !colorMatrix.isEmpty, e.count == labels.dim else { return nil }
        var cos = [Float](repeating: 0, count: names.count)
        vDSP_mmul(colorMatrix, 1, e, 1, &cos, 1, vDSP_Length(names.count), 1, vDSP_Length(labels.dim))
        guard let best = cos.indices.max(by: { cos[$0] < cos[$1] }) else { return nil }
        return names[best]
    }

    /// Le prime `limit` famiglie per probabilità (softmax), rappresentate dal loro modello più probabile.
    func rank(embedding: [Float], limit: Int = 3) -> [VehicleCandidate] {
        let count = labels.models.count
        guard embedding.count == labels.dim, count > 0 else { return [] }
        let norm = sqrt(vDSP.sumOfSquares(embedding))
        guard norm > 0 else { return [] }
        let e = vDSP.divide(embedding, norm)
        let colorName = color(embedding: e)

        var cos = [Float](repeating: 0, count: count)
        vDSP_mmul(matrix, 1, e, 1, &cos, 1, vDSP_Length(count), 1, vDSP_Length(labels.dim))
        let logits = vDSP.add(vDSP.multiply(labels.logitScale, cos), prior)
        let top = vDSP.maximum(logits)
        let exp = logits.map { Foundation.exp($0 - top) }
        let total = vDSP.sum(exp)

        var families: [Int: (best: Int, p: Float)] = [:]
        // Abbastanza modelli da riempire `limit` famiglie (più modelli per famiglia).
        for i in exp.indices.sorted(by: { exp[$0] > exp[$1] }).prefix(max(50, limit * 4)) {
            let family = labels.models[i].family
            let p = exp[i] / total
            families[family] = families[family].map { ($0.best, $0.p + p) } ?? (i, p)
        }
        return families.values.sorted { $0.p > $1.p }.prefix(limit).map { best, p in
            let entry = labels.models[best]
            return VehicleCandidate(make: entry.make, model: entry.model,
                                    yearEstimate: Self.year(entry), confidence: Double(min(p, 1)),
                                    colorName: colorName, catalogModelId: entry.id)
        }
    }

    /// Metà del periodo di produzione, se noto per intero; altrimenti la sceglie il flusso di salvataggio.
    static func year(_ entry: Entry) -> Int? {
        guard let start = entry.yearStart, let end = entry.yearEnd else { return nil }
        return (start + end) / 2
    }
}
