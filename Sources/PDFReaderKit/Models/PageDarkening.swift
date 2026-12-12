import AppKit
import CoreImage

/// Darkens PDF pages for dark themes.
///
/// A full color invert also flips annotation colors (a yellow highlight
/// becomes blue). So only near-neutral pixels — paper and black text — are
/// inverted. Colored pixels keep the exact color the PDF rendered.
///
/// The rule is a color cube (LUT) so it can be applied both to a rendered
/// page image and to the live `PDFView` through `NSView.contentFilters`.
public enum PageDarkening {
    /// Color cube resolution per channel. 32 keeps the threshold edges
    /// smooth enough for paper and highlights.
    private static let cubeDimension = 32

    /// Largest max-minus-min channel spread that still counts as neutral
    /// paper or ink. Lower it to protect pale highlight colors.
    private static let chromaThreshold: CGFloat = 28.0 / 255.0

    /// New filter instance for one view or image. Callers keep it alive.
    public static func filter() -> CIFilter? {
        guard let filter = CIFilter(name: "CIColorCube") else { return nil }
        filter.setValue(cubeDimension, forKey: "inputCubeDimension")
        filter.setValue(cubeData, forKey: "inputCubeData")
        return filter
    }

    /// Returns a dark-paper copy of `image` with colored marks unchanged.
    public static func darkPage(_ image: NSImage) -> NSImage {
        guard let tiff = image.tiffRepresentation,
              let source = CIImage(data: tiff),
              let filter = filter()
        else { return image }
        filter.setValue(source, forKey: kCIInputImageKey)
        guard let output = filter.outputImage,
              let cgImage = context.createCGImage(output, from: source.extent)
        else { return image }
        return NSImage(cgImage: cgImage, size: image.size)
    }

    private static let context = CIContext()

    /// Cube data in Core Image's order: red varies fastest, then green,
    /// then blue; four floats per entry (RGBA, premultiplied).
    private static let cubeData: Data = {
        let dimension = cubeDimension
        let step = Float(1) / Float(dimension - 1)
        let threshold = Float(chromaThreshold)
        var values = [Float](repeating: 0, count: dimension * dimension * dimension * 4)
        var offset = 0
        for b in 0 ..< dimension {
            let blue = Float(b) * step
            for g in 0 ..< dimension {
                let green = Float(g) * step
                for r in 0 ..< dimension {
                    let red = Float(r) * step
                    let neutral = max(red, max(green, blue)) - min(red, min(green, blue)) < threshold
                    values[offset] = neutral ? 1 - red : red
                    values[offset + 1] = neutral ? 1 - green : green
                    values[offset + 2] = neutral ? 1 - blue : blue
                    values[offset + 3] = 1
                    offset += 4
                }
            }
        }
        return values.withUnsafeBufferPointer { Data(buffer: $0) }
    }()
}
