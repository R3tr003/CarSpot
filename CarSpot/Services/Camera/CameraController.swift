import AVFoundation
import UIKit
import os

private let cameraLog = Logger(subsystem: "com.carspot.andrea.app", category: "camera")

/// Errori di scatto lato app (quelli di AVFoundation passano così come sono).
enum CameraError: Error {
    case notReady, busy, noData
}

/// Thin AVFoundation wrapper. Exposes an async `capturePhoto()` and a session for
/// the preview layer. On devices without a camera (the simulator) the status is
/// `.unavailable` and the UI falls back to the photo library.
///
/// AVFoundation types aren't `Sendable`; all hardware access is confined to
/// `sessionQueue` and bridged with deliberate `nonisolated(unsafe)` bindings.
@MainActor
@Observable
final class CameraController: NSObject {

    enum Status { case idle, configuring, ready, unavailable, denied }

    private(set) var status: Status = .idle
    /// Vero mentre uno scatto è in volo (il pulsante si disabilita).
    private(set) var isCapturing = false

    nonisolated(unsafe) let session = AVCaptureSession()
    nonisolated(unsafe) private let photoOutput = AVCapturePhotoOutput()
    private var captureContinuation: CheckedContinuation<Data, Error>?
    private let sessionQueue = DispatchQueue(label: "com.carspot.camera.session")
    /// Dimensioni di scatto scelte in configurazione (lato lungo ≥ 2016 px, le più piccole).
    private var photoDimensions: CMVideoDimensions?
    /// Inizio dell'apertura, per misurare quanto passa prima che la sessione giri
    /// (`camera.ready`). Si azzera dopo la misura o se la fotocamera non è utilizzabile.
    private var openedAt: ContinuousClock.Instant?

    /// Zoom come lo mostra l'app Fotocamera (0,5× ultra-grandangolo, 1× principale, 3×/5× tele).
    private(set) var zoom: CGFloat = 1
    /// Tasti rapidi: uno per obiettivo fisico, più il 2× digitale se manca il tele.
    private(set) var zoomPresets: [CGFloat] = []
    private var zoomRange: ClosedRange<CGFloat> = 1...1
    /// Fattore AVFoundation = zoom mostrato / moltiplicatore (0,5 con l'ultra-grandangolo).
    private var zoomMultiplier: CGFloat = 1
    /// Oltre il 10× il ritaglio digitale è troppo impastato per riconoscere l'auto.
    private static let maxDisplayZoom: CGFloat = 10
    nonisolated(unsafe) private var device: AVCaptureDevice?

    var isAvailable: Bool { status == .ready }

    /// Idempotente e riavviabile: configura una sola volta, poi avvia solo la sessione.
    /// Rilegge il permesso se era negato (l'utente può averlo abilitato da Impostazioni).
    func prepare() async {
        switch status {
        case .configuring: return
        case .ready: start(); return
        case .unavailable: return
        case .idle, .denied: break
        }
        openedAt = .now

        // Senza fotocamera (simulatore) non chiediamo nemmeno il permesso.
        guard AVCaptureDevice.default(.builtInWideAngleCamera, for: .video, position: .back) != nil else {
            cameraLog.notice("Nessuna fotocamera posteriore disponibile")
            markUnavailable(.unavailable, reason: "no_device")
            return
        }

        switch AVCaptureDevice.authorizationStatus(for: .video) {
        case .authorized:
            break
        case .notDetermined:
            status = .configuring
            let granted = await AVCaptureDevice.requestAccess(for: .video)
            AppServices.analytics.track(.permissionAnswered(permission: .camera, granted: granted))
            if !granted { markUnavailable(.denied, reason: "denied"); return }
            // Il tempo passato davanti all'alert di sistema non conta come attesa.
            openedAt = .now
        default:
            markUnavailable(.denied, reason: "denied")
            return
        }

        status = .configuring
        if let setup = await configureSession() {
            photoDimensions = setup.dimensions
            applyZoomSetup(setup)
            status = .ready
            start()
        } else {
            markUnavailable(.unavailable, reason: "config_failed")
        }
    }

    /// Fotocamera non utilizzabile: conta il motivo (no_device | denied | config_failed)
    /// solo al cambio di stato, così riprovare dopo un rifiuto non gonfia il conteggio.
    private func markUnavailable(_ new: Status, reason: String) {
        let changed = status != new
        status = new
        openedAt = nil
        guard changed else { return }
        AppServices.errors.metric(count: "camera.unavailable", attributes: ["reason": .string(reason)])
    }

    /// Dimensioni di scatto e geometria dello zoom lette in configurazione.
    private struct Setup: Sendable {
        var dimensions: CMVideoDimensions
        var minFactor: CGFloat
        var maxFactor: CGFloat
        var multiplier: CGFloat
        var switchOvers: [CGFloat]
    }

    /// La camera posteriore virtuale più completa: passa da sola tra gli obiettivi durante lo zoom.
    private static func backCamera() -> AVCaptureDevice? {
        for type: AVCaptureDevice.DeviceType in [.builtInTripleCamera, .builtInDualWideCamera,
                                                  .builtInDualCamera, .builtInWideAngleCamera] {
            if let device = AVCaptureDevice.default(type, for: .video, position: .back) { return device }
        }
        return nil
    }

    /// Configura input/output. Ritorna dimensioni e zoom, `nil` se fallisce.
    private func configureSession() async -> Setup? {
        guard let found = Self.backCamera() else {
            cameraLog.error("Fotocamera posteriore assente")
            return nil
        }
        device = found
        nonisolated(unsafe) let device = found
        nonisolated(unsafe) let session = self.session
        nonisolated(unsafe) let photoOutput = self.photoOutput
        return await withCheckedContinuation { continuation in
            sessionQueue.async {
                session.beginConfiguration()
                defer { session.commitConfiguration() }
                session.sessionPreset = .photo

                do {
                    let input = try AVCaptureDeviceInput(device: device)
                    guard session.canAddInput(input) else {
                        cameraLog.error("Impossibile aggiungere l'input video")
                        continuation.resume(returning: nil); return
                    }
                    session.addInput(input)
                } catch {
                    cameraLog.error("Input fotocamera non creato: \(error.localizedDescription)")
                    AppServices.errors.record(error, area: .camera, step: "configure_input")
                    continuation.resume(returning: nil); return
                }
                guard session.canAddOutput(photoOutput) else {
                    cameraLog.error("Impossibile aggiungere l'output foto")
                    continuation.resume(returning: nil); return
                }
                session.addOutput(photoOutput)

                // Scatto più piccolo e veloce: il riconoscimento usa comunque ≤1600 px.
                let dimensions = pickPhotoDimensions(from: device.activeFormat.supportedMaxPhotoDimensions)
                if let dimensions {
                    photoOutput.maxPhotoDimensions = dimensions
                    cameraLog.info("Dimensioni di scatto: \(dimensions.width)x\(dimensions.height)")
                }
                photoOutput.maxPhotoQualityPrioritization = .speed

                // La camera virtuale parte dall'obiettivo più largo: si apre sull'1× come l'app Fotocamera.
                let multiplier = device.displayVideoZoomFactorMultiplier
                let minFactor = device.minAvailableVideoZoomFactor
                let maxFactor = device.maxAvailableVideoZoomFactor
                do {
                    try device.lockForConfiguration()
                    device.videoZoomFactor = min(max(1 / multiplier, minFactor), maxFactor)
                    device.unlockForConfiguration()
                } catch {
                    cameraLog.error("Zoom iniziale non impostato: \(error.localizedDescription)")
                }
                continuation.resume(returning: Setup(
                    dimensions: dimensions ?? CMVideoDimensions(width: 0, height: 0),
                    minFactor: minFactor, maxFactor: maxFactor, multiplier: multiplier,
                    switchOvers: device.virtualDeviceSwitchOverVideoZoomFactors.map { CGFloat(truncating: $0) }))
            }
        }
    }

    private func applyZoomSetup(_ setup: Setup) {
        zoomMultiplier = setup.multiplier
        let lower = setup.minFactor * setup.multiplier
        let upper = max(lower, min(setup.maxFactor * setup.multiplier, Self.maxDisplayZoom))
        zoomRange = lower...upper
        zoom = min(max(1, lower), upper)
        zoomPresets = Self.presets(lower: lower, upper: upper,
                                   lenses: setup.switchOvers.map { $0 * setup.multiplier })
    }

    /// 0,5× (se c'è), 1×, un tasto per ogni tele; 2× digitale se l'ultimo obiettivo è sotto il 2×.
    nonisolated static func presets(lower: CGFloat, upper: CGFloat, lenses: [CGFloat]) -> [CGFloat] {
        var values = [lower, 1] + lenses
        if (values.max() ?? 1) < 2 { values.append(2) }
        let rounded = values.map { ($0 * 10).rounded() / 10 }.filter { $0 >= lower - 0.01 && $0 <= upper + 0.01 }
        return Array(Set(rounded)).sorted()
    }

    /// Zoom in unità mostrate. `ramp` per i tasti (passaggio morbido), diretto per il pizzico.
    func setZoom(_ value: CGFloat, ramp: Bool = false) {
        guard status == .ready, let device else { return }
        let clamped = min(max(value, zoomRange.lowerBound), zoomRange.upperBound)
        guard clamped != zoom || ramp else { return }
        zoom = clamped
        let factor = clamped / zoomMultiplier
        nonisolated(unsafe) let unsafeDevice = device
        sessionQueue.async {
            do {
                try unsafeDevice.lockForConfiguration()
                if ramp {
                    unsafeDevice.ramp(toVideoZoomFactor: factor, withRate: 8)
                } else {
                    unsafeDevice.cancelVideoZoomRamp()
                    unsafeDevice.videoZoomFactor = factor
                }
                unsafeDevice.unlockForConfiguration()
            } catch {
                cameraLog.error("Zoom non impostato: \(error.localizedDescription)")
            }
        }
    }

    func start() {
        nonisolated(unsafe) let session = self.session
        sessionQueue.async { [weak self] in
            if !session.isRunning { session.startRunning() }
            let running = session.isRunning
            Task { @MainActor [weak self] in self?.sessionDidStart(running: running) }
        }
    }

    /// Prima volta che la sessione gira dopo l'apertura: misura `camera.ready` (ms).
    private func sessionDidStart(running: Bool) {
        guard running, let openedAt else { return }
        self.openedAt = nil
        let elapsed = ContinuousClock.now - openedAt
        AppServices.errors.metric(distribution: "camera.ready", value: elapsed.telemetryMilliseconds,
                                  unit: .millisecond)
    }

    func stop() {
        nonisolated(unsafe) let session = self.session
        sessionQueue.async {
            if session.isRunning { session.stopRunning() }
        }
    }

    /// Scatta e ritorna i dati grezzi (HEIC/JPEG): nessuna decodifica sul main actor.
    func capturePhoto() async throws -> Data {
        guard status == .ready else { throw CameraError.notReady }
        guard captureContinuation == nil else { throw CameraError.busy }
        isCapturing = true
        defer { isCapturing = false }

        nonisolated(unsafe) let photoOutput = self.photoOutput
        let delegate = self
        nonisolated(unsafe) let settings = AVCapturePhotoSettings()
        settings.photoQualityPrioritization = .speed
        if let dimensions = photoDimensions, dimensions.width > 0 {
            settings.maxPhotoDimensions = dimensions
        }
        return try await withCheckedThrowingContinuation { continuation in
            self.captureContinuation = continuation
            sessionQueue.async {
                photoOutput.capturePhoto(with: settings, delegate: delegate)
            }
        }
    }
}

/// Le dimensioni supportate più piccole con lato lungo ≥ 2016 px (altrimenti le più grandi).
private func pickPhotoDimensions(from supported: [CMVideoDimensions]) -> CMVideoDimensions? {
    func area(_ d: CMVideoDimensions) -> Int64 { Int64(d.width) * Int64(d.height) }
    let enough = supported.filter { max($0.width, $0.height) >= 2016 }
    return enough.min { area($0) < area($1) } ?? supported.max { area($0) < area($1) }
}

extension CameraController: AVCapturePhotoCaptureDelegate {
    nonisolated func photoOutput(_ output: AVCapturePhotoOutput,
                                 didFinishProcessingPhoto photo: AVCapturePhoto,
                                 error: Error?) {
        // Il delegate gira su una coda AVFoundation: estrae il risultato e
        // riprende la continuation (stato main-actor) sul main actor.
        let result: Result<Data, Error>
        if let error {
            cameraLog.error("Scatto fallito: \(error.localizedDescription)")
            AppServices.errors.record(error, area: .camera, step: "capture_photo")
            result = .failure(error)
        } else if let data = photo.fileDataRepresentation() {
            result = .success(data)
        } else {
            cameraLog.error("Scatto senza dati")
            result = .failure(CameraError.noData)
        }
        Task { @MainActor in
            let continuation = captureContinuation
            captureContinuation = nil
            continuation?.resume(with: result)
        }
    }
}
