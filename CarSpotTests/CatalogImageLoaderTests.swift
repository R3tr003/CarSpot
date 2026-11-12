import Testing
import Foundation
import Synchronization
import UIKit
@testable import CarSpot

/// Risponde solo agli url con una risposta registrata; gli altri restano appesi finché
/// non vengono annullati, come un download lento.
private final class ImageStubProtocol: URLProtocol, @unchecked Sendable {
    struct Log {
        var started: Set<URL> = []
        var stopped: Set<URL> = []
        var responses: [URL: Data] = [:]
    }
    static let log = Mutex(Log())
    static let host = "catalog-image-test.invalid"

    override class func canInit(with request: URLRequest) -> Bool { request.url?.host == host }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }

    override func startLoading() {
        guard let url = request.url else { return }
        let data = Self.log.withLock { log -> Data? in
            log.started.insert(url)
            return log.responses[url]
        }
        guard let data, let response = HTTPURLResponse(url: url, statusCode: 200, httpVersion: nil, headerFields: nil) else { return }
        client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: data)
        client?.urlProtocolDidFinishLoading(self)
    }

    override func stopLoading() {
        guard let url = request.url else { return }
        Self.log.withLock { _ = $0.stopped.insert(url) }
    }
}

/// Le celle uscite dallo schermo annullano il download, senza segnarlo come fallito.
@Suite(.serialized)
struct CatalogImageLoaderTests {
    private let loader = CatalogImageLoader.shared

    init() { URLProtocol.registerClass(ImageStubProtocol.self) }

    private func uniqueURL() -> URL {
        URL(string: "https://\(ImageStubProtocol.host)/\(UUID().uuidString).png")!
    }

    private func waitUntil(_ condition: (ImageStubProtocol.Log) -> Bool) async -> Bool {
        for _ in 0..<100 {
            if ImageStubProtocol.log.withLock({ condition($0) }) { return true }
            try? await Task.sleep(for: .milliseconds(50))
        }
        return false
    }

    @Test func downloadAnnullatoSiFermaESiPuoRiprovare() async throws {
        let url = uniqueURL()
        let waiter = Task { await loader.image(for: url, maxPixel: 32) }
        #expect(await waitUntil { $0.started.contains(url) })

        waiter.cancel()
        #expect(await waitUntil { $0.stopped.contains(url) })
        #expect(await waiter.value == nil)

        // Non finisce tra i fallimenti: al ritorno della cella l'immagine arriva.
        let png = UIGraphicsImageRenderer(size: CGSize(width: 4, height: 4)).pngData { context in
            UIColor.red.setFill()
            context.fill(CGRect(x: 0, y: 0, width: 4, height: 4))
        }
        ImageStubProtocol.log.withLock { $0.responses[url] = png }
        let image = await loader.image(for: url, maxPixel: 32)
        #expect(image != nil)
    }

    @Test func downloadCondivisoSiAnnullaSoloConLUltimaCella() async throws {
        let url = uniqueURL()
        let first = Task { await loader.image(for: url, maxPixel: 32) }
        let second = Task { await loader.image(for: url, maxPixel: 32) }
        #expect(await waitUntil { $0.started.contains(url) })

        first.cancel()
        try await Task.sleep(for: .milliseconds(300))
        #expect(ImageStubProtocol.log.withLock { !$0.stopped.contains(url) })

        second.cancel()
        #expect(await waitUntil { $0.stopped.contains(url) })
    }
}
