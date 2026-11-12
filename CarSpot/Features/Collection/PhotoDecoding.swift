import ImageIO
import Foundation

/// Miniatura già decodificata, passabile tra isolation.
struct DecodedPhoto: @unchecked Sendable {
    let image: CGImage
}

/// Decodifica ImageIO fuori dal main actor (orientamento applicato).
@concurrent
func decodePhoto(_ data: Data, maxPixel: Int) async -> DecodedPhoto? {
    guard let source = CGImageSourceCreateWithData(data as CFData, nil) else { return nil }
    let options: [CFString: Any] = [
        kCGImageSourceCreateThumbnailFromImageAlways: true,
        kCGImageSourceCreateThumbnailWithTransform: true,
        kCGImageSourceThumbnailMaxPixelSize: maxPixel
    ]
    guard let cg = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary) else { return nil }
    return DecodedPhoto(image: cg)
}
