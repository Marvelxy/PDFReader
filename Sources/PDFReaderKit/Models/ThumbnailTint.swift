import AppKit

/// Prepares page thumbnails for dark themes.
///
/// A full color invert also flips annotation colors (a yellow highlight
/// becomes blue). So only near-neutral pixels — paper and black text — are
/// inverted. Colored pixels keep the exact color PDFKit rendered.
public enum ThumbnailTint {
    /// Returns a dark-paper copy of `image` with colored marks unchanged.
    public static func darkPage(_ image: NSImage) -> NSImage {
        let size = image.size
        guard size.width >= 1, size.height >= 1 else { return image }
        let width = Int(size.width.rounded())
        let height = Int(size.height.rounded())
        guard let bitmap = NSBitmapImageRep(
            bitmapDataPlanes: nil,
            pixelsWide: width,
            pixelsHigh: height,
            bitsPerSample: 8,
            samplesPerPixel: 4,
            hasAlpha: true,
            isPlanar: false,
            colorSpaceName: .deviceRGB,
            bytesPerRow: width * 4,
            bitsPerPixel: 32
        ) else { return image }
        bitmap.size = size

        NSGraphicsContext.saveGraphicsState()
        guard let context = NSGraphicsContext(bitmapImageRep: bitmap) else {
            NSGraphicsContext.restoreGraphicsState()
            return image
        }
        NSGraphicsContext.current = context
        image.draw(
            in: NSRect(origin: .zero, size: size),
            from: .zero,
            operation: .copy,
            fraction: 1
        )
        context.flushGraphics()
        NSGraphicsContext.restoreGraphicsState()

        guard let data = bitmap.bitmapData else { return image }
        let bytesPerRow = bitmap.bytesPerRow
        for y in 0 ..< height {
            let row = data.advanced(by: y * bytesPerRow)
            for x in 0 ..< width {
                let pixel = row.advanced(by: x * 4)
                let r = Int(pixel[0])
                let g = Int(pixel[1])
                let b = Int(pixel[2])
                let maxChannel = max(r, max(g, b))
                let minChannel = min(r, min(g, b))
                // A colored pixel (highlight, note, image) keeps its color.
                guard maxChannel - minChannel < chromaThreshold else { continue }
                pixel[0] = UInt8(255 - r)
                pixel[1] = UInt8(255 - g)
                pixel[2] = UInt8(255 - b)
            }
        }

        let result = NSImage(size: size)
        result.addRepresentation(bitmap)
        return result
    }

    /// Largest max-minus-min channel spread (0...255) that still counts as
    /// neutral paper or ink. Lower it to protect pale highlight colors.
    private static let chromaThreshold = 28
}
