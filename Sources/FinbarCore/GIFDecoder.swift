import CoreGraphics
import Foundation
import ImageIO

/// Decoded frames of a GIF, ready to draw.
public struct GIFAnimation {
    public let frames: [CGImage]
    /// Seconds per frame.
    public let delays: [Double]
    /// Size of each frame in pixels.
    public let pixelSize: CGSize

    public var duration: Double { delays.reduce(0, +) }
    public var aspectRatio: CGFloat { pixelSize.height > 0 ? pixelSize.width / pixelSize.height : 1 }
}

public enum GIFDecodeError: Error, CustomStringConvertible {
    case unreadable(String)
    case noFrames(String)
    case tooLarge(String)

    public var description: String {
        switch self {
        case .unreadable(let name): return "\(name): not a readable GIF"
        case .noFrames(let name): return "\(name): has no frames"
        case .tooLarge(let name): return "\(name): frames are too large"
        }
    }
}

/// Decodes GIFs with ImageIO and shrinks big frames so memory stays small.
public enum GIFDecoder {
    /// The Touch Bar is 30 pt tall at 2x, so 60 px fill it; 2x scale needs 120 px.
    public static let maxPixelHeight = 120
    public static let maxFrames = 300
    /// Decoded pixels across all frames of one GIF (~64 MB of RGBA).
    public static let maxTotalPixels = 16_000_000
    public static let maxSourceDimension = 4096

    public static func decode(url: URL, smooth: Bool) throws -> GIFAnimation {
        let name = url.lastPathComponent
        guard let source = CGImageSourceCreateWithURL(url as CFURL, [kCGImageSourceShouldCache: false] as CFDictionary) else {
            throw GIFDecodeError.unreadable(name)
        }
        let count = min(CGImageSourceGetCount(source), maxFrames)
        guard count > 0 else { throw GIFDecodeError.noFrames(name) }

        var frames: [CGImage] = []
        var delays: [Double] = []
        var totalPixels = 0
        for index in 0..<count {
            guard let image = CGImageSourceCreateImageAtIndex(source, index, nil) else { continue }
            guard image.width <= maxSourceDimension, image.height <= maxSourceDimension else {
                throw GIFDecodeError.tooLarge(name)
            }
            let frame = downscaled(image, smooth: smooth)
            totalPixels += frame.width * frame.height
            if totalPixels > maxTotalPixels { break }
            frames.append(frame)
            delays.append(delay(source: source, index: index))
        }
        guard let first = frames.first else { throw GIFDecodeError.noFrames(name) }
        return GIFAnimation(frames: frames, delays: delays, pixelSize: CGSize(width: first.width, height: first.height))
    }

    /// Browsers treat delays under 20 ms as 100 ms; we do the same.
    static func delay(source: CGImageSource, index: Int) -> Double {
        let properties = CGImageSourceCopyPropertiesAtIndex(source, index, nil) as? [CFString: Any]
        let gif = properties?[kCGImagePropertyGIFDictionary] as? [CFString: Any]
        let value = (gif?[kCGImagePropertyGIFUnclampedDelayTime] as? Double)
            ?? (gif?[kCGImagePropertyGIFDelayTime] as? Double) ?? 0.1
        return value < 0.02 ? 0.1 : min(value, 10)
    }

    static func downscaled(_ image: CGImage, smooth: Bool) -> CGImage {
        guard image.height > maxPixelHeight else { return image }
        let height = maxPixelHeight
        let width = max(1, Int((Double(image.width) * Double(height) / Double(image.height)).rounded()))
        guard let space = CGColorSpace(name: CGColorSpace.sRGB),
              let context = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
                                      space: space, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else {
            return image
        }
        context.interpolationQuality = smooth ? .high : .none
        context.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
        return context.makeImage() ?? image
    }
}
