import AppKit
import CoreImage

/// Darkens PDF pages for dark themes.
///
/// A full color invert also flips annotation colors (a yellow highlight
/// becomes blue) and always ends up black. So only near-neutral pixels —
/// paper and black text — are remapped: paper takes the theme's paper color
/// and ink turns light. Colored pixels keep the exact color the PDF
/// rendered.
///
/// The rule is a color cube (LUT) so it can be applied both to a rendered
/// page image and to the live `PDFView` through `NSView.contentFilters`.
public enum PageDarkening {
    /// Color cube resolution per channel. 32 keeps the threshold edges
    /// smooth enough for paper and highlights.
    private static let cubeDimension = 32

    /// Largest max-minus-min channel spread that still counts as neutral
    /// paper or ink. Lower it to protect pale highlight colors.
    private static let chromaThreshold: Float = 28.0 / 255.0

    /// Brightest channel allowed for a colored pixel. A yellow highlight is
    /// dimmed to a dark amber, so the light text on it reads.
    private static let coloredBrightness: Float = 0.30

    /// Cube values are sRGB, so the result is the same in the thumbnail
    /// context and in the viewer's filter pipeline.
    private static let cubeColorSpace = CGColorSpace(name: CGColorSpace.sRGB)
        ?? CGColorSpaceCreateDeviceRGB()

    /// New filter instance for one view or image. Callers keep it alive.
    public static func filter(paper: NSColor) -> CIFilter? {
        guard let filter = CIFilter(name: "CIColorCubeWithColorSpace") else { return nil }
        filter.setValue(cubeDimension, forKey: "inputCubeDimension")
        filter.setValue(cubeData(paper: paper), forKey: "inputCubeData")
        filter.setValue(cubeColorSpace, forKey: "inputColorSpace")
        return filter
    }

    /// Returns a copy of `image` on `paper`-colored paper, with colored
    /// marks unchanged.
    public static func darkPage(_ image: NSImage, paper: NSColor) -> NSImage {
        guard let tiff = image.tiffRepresentation,
              let source = CIImage(data: tiff),
              let filter = filter(paper: paper)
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
    private static func cubeData(paper: NSColor) -> Data {
        let rgb = paper.usingColorSpace(.sRGB) ?? paper
        let paperRed = Float(rgb.redComponent)
        let paperGreen = Float(rgb.greenComponent)
        let paperBlue = Float(rgb.blueComponent)
        let dimension = cubeDimension
        let step = Float(1) / Float(dimension - 1)
        let threshold = chromaThreshold
        var values = [Float](repeating: 0, count: dimension * dimension * dimension * 4)
        var offset = 0
        for b in 0 ..< dimension {
            let blue = Float(b) * step
            for g in 0 ..< dimension {
                let green = Float(g) * step
                for r in 0 ..< dimension {
                    let red = Float(r) * step
                    let neutral = max(red, max(green, blue)) - min(red, min(green, blue)) < threshold
                    if neutral {
                        // Paper (white) lands on the theme paper color,
                        // black ink goes light, greys in between.
                        let ink = 1 - (red + green + blue) / 3
                        values[offset] = paperRed + (1 - paperRed) * ink
                        values[offset + 1] = paperGreen + (1 - paperGreen) * ink
                        values[offset + 2] = paperBlue + (1 - paperBlue) * ink
                    } else {
                        // Colored marks keep their hue, but bright fills
                        // (yellow highlight) are dimmed so the light text on
                        // top of them stays readable.
                        let brightest = max(red, max(green, blue))
                        let scale = brightest > coloredBrightness ? coloredBrightness / brightest : 1
                        values[offset] = red * scale
                        values[offset + 1] = green * scale
                        values[offset + 2] = blue * scale
                    }
                    values[offset + 3] = 1
                    offset += 4
                }
            }
        }
        return values.withUnsafeBufferPointer { Data(buffer: $0) }
    }
}
