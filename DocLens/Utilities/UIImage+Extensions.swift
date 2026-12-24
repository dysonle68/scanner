import UIKit
import ImageIO

extension UIImage {
    /// Draws the image into an `.up`-oriented bitmap so Core Image and Vision coordinates match UIKit 1:1.
    func normalizedOrientation() -> UIImage {
        if imageOrientation == .up { return self }
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1.0
        format.opaque = false
        return UIGraphicsImageRenderer(size: size, format: format).image { _ in
            draw(in: CGRect(origin: .zero, size: size))
        }
    }

    /// Downsamples an image file at `url` using ImageIO without decoding the full bitmap into memory.
    static func downsampled(at url: URL, maxPixelSize: CGFloat) -> UIImage? {
        let sourceOptions = [kCGImageSourceShouldCache: false] as CFDictionary
        guard let source = CGImageSourceCreateWithURL(url as CFURL, sourceOptions) else {
            return nil
        }
        return downsampled(from: source, maxPixelSize: maxPixelSize)
    }

    /// Downsamples raw encoded image data without decoding the full bitmap into memory.
    static func downsampled(data: Data, maxPixelSize: CGFloat) -> UIImage? {
        let sourceOptions = [kCGImageSourceShouldCache: false] as CFDictionary
        guard let source = CGImageSourceCreateWithData(data as CFData, sourceOptions) else {
            return nil
        }
        return downsampled(from: source, maxPixelSize: maxPixelSize)
    }

    private static func downsampled(from source: CGImageSource, maxPixelSize: CGFloat) -> UIImage? {
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceShouldCacheImmediately: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: max(32, maxPixelSize)
        ]
        guard let cgImage = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary) else {
            return nil
        }
        return UIImage(cgImage: cgImage)
    }

    /// Resizes image proportionally if its longest edge exceeds `maxEdge`.
    func resized(maxLongEdge maxEdge: CGFloat) -> UIImage {
        let pixelWidth = size.width * scale
        let pixelHeight = size.height * scale
        let longEdge = max(pixelWidth, pixelHeight)
        guard longEdge > maxEdge else { return self }

        let ratio = maxEdge / longEdge
        let newSize = CGSize(width: round(pixelWidth * ratio), height: round(pixelHeight * ratio))
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1.0
        format.opaque = false
        return UIGraphicsImageRenderer(size: newSize, format: format).image { _ in
            draw(in: CGRect(origin: .zero, size: newSize))
        }
    }

    /// Crops a square region around a normalized top-left point (used by loupe & previews).
    func croppedNormalized(rect: CGRect) -> UIImage? {
        guard let cgImage = self.cgImage else { return nil }
        let width = CGFloat(cgImage.width)
        let height = CGFloat(cgImage.height)
        let pixelRect = CGRect(
            x: max(0, rect.minX * width),
            y: max(0, rect.minY * height),
            width: min(width, rect.width * width),
            height: min(height, rect.height * height)
        ).integral
        guard pixelRect.width > 1, pixelRect.height > 1,
              let cropped = cgImage.cropping(to: pixelRect) else {
            return nil
        }
        return UIImage(cgImage: cropped, scale: 1.0, orientation: .up)
    }
}
