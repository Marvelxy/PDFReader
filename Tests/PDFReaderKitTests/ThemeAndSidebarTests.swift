import AppKit
import SwiftUI
import XCTest

@testable import PDFReaderKit

final class ThemeAndSidebarTests: XCTestCase {
    @MainActor
    func testAppThemeCasesCoverLightDarkAndPro() {
        let names = Set(AppTheme.allCases.map { $0.displayName })
        XCTAssertTrue(names.contains("Light"))
        XCTAssertTrue(names.contains("Dark"))
        XCTAssertTrue(names.contains("Monokai Light"))
        XCTAssertTrue(names.contains("Monokai Dark"))
        XCTAssertTrue(names.contains("Monokai Pro"))
        XCTAssertTrue(names.contains("Dark Pro"))
        XCTAssertTrue(names.contains("GitHub Light"))
        XCTAssertTrue(names.contains("Solarized Light"))
        XCTAssertTrue(names.contains("One Dark Pro"))
        XCTAssertTrue(names.contains("Dracula"))
        XCTAssertTrue(names.contains("Tokyo Night"))
    }

    @MainActor
    func testAppThemeDarkPagesAndSchemes() {
        XCTAssertNil(AppTheme.light.darkPaper)
        XCTAssertNotNil(AppTheme.dark.darkPaper)
        XCTAssertNil(AppTheme.monokaiLight.darkPaper)
        XCTAssertNotNil(AppTheme.monokaiDark.darkPaper)
        XCTAssertNotNil(AppTheme.monokaiPro.darkPaper)
        XCTAssertNotNil(AppTheme.darkPro.darkPaper)
        XCTAssertEqual(AppTheme.light.preferredColorScheme, .light)
        XCTAssertEqual(AppTheme.dark.preferredColorScheme, .dark)
        XCTAssertNil(AppTheme.system.preferredColorScheme)

        // VS Code inspired themes: light ones keep white pages, dark ones
        // use a dark paper color (and with it the sidebar thumbnails).
        for theme in [AppTheme.githubLight, .solarizedLight] {
            XCTAssertEqual(theme.preferredColorScheme, .light)
            XCTAssertNil(theme.darkPaper)
        }
        for theme in [AppTheme.oneDarkPro, .dracula, .tokyoNight] {
            XCTAssertEqual(theme.preferredColorScheme, .dark)
            XCTAssertNotNil(theme.darkPaper)
        }
    }

    @MainActor
    func testAppThemePersistsAcrossRelaunch() {
        UserDefaults.standard.removeObject(forKey: "com.pdfreader.appTheme.v1")
        let state = PDFReaderState()
        state.appTheme = .monokaiDark
        XCTAssertEqual(PDFReaderState().appTheme, .monokaiDark)
        state.appTheme = .system
        UserDefaults.standard.removeObject(forKey: "com.pdfreader.appTheme.v1")
    }

    @MainActor
    func testThumbnailZoomClampsAndHelpers() {
        let state = PDFReaderState()
        state.thumbnailScale = 10
        XCTAssertEqual(state.thumbnailScale, 5.0)
        state.thumbnailScale = 0.1
        XCTAssertEqual(state.thumbnailScale, 0.5)
        state.resetThumbnailZoom()
        XCTAssertEqual(state.thumbnailScale, 1.0)
        state.zoomThumbnailsIn()
        XCTAssertEqual(state.thumbnailScale, 1.25)
        state.zoomThumbnailsOut()
        XCTAssertEqual(state.thumbnailScale, 1.0)
    }

    @MainActor
    func testLegacyNightModeAliasMapsToTheme() {
        let state = PDFReaderState()
        state.appTheme = .light
        XCTAssertFalse(state.nightMode)
        XCTAssertFalse(state.usesDarkPages)
        state.nightMode = true
        XCTAssertEqual(state.appTheme, .dark)
        XCTAssertTrue(state.usesDarkPages)
    }

    @MainActor
    func testReadingProgressTracksCurrentPage() {
        let state = PDFReaderState()
        XCTAssertEqual(state.readingProgress, 0)
        XCTAssertEqual(state.readingPercentage, 0)

        state.pageCount = 10
        state.currentPageIndex = 0
        XCTAssertEqual(state.readingPercentage, 0)
        state.currentPageIndex = 4
        XCTAssertEqual(state.readingProgress, 4.0 / 9.0, accuracy: 0.0001)
        XCTAssertEqual(state.readingPercentage, 44)
        state.currentPageIndex = 9
        XCTAssertEqual(state.readingPercentage, 100)
    }

    @MainActor
    func testDarkThumbnailKeepsAnnotationColors() {
        // Left half white paper, right half a yellow highlight. Sampled at
        // the interior, since edge pixels blend with their neighbour.
        let source = NSImage(size: NSSize(width: 20, height: 10))
        source.lockFocus()
        NSColor.white.setFill()
        NSRect(x: 0, y: 0, width: 10, height: 10).fill()
        NSColor(srgbRed: 1.0, green: 1.0, blue: 0.0, alpha: 1.0).setFill()
        NSRect(x: 10, y: 0, width: 10, height: 10).fill()
        source.unlockFocus()

        let paperColor = AppTheme.tokyoNight.darkPaper ?? .black
        let dark = PageDarkening.darkPage(source, paper: paperColor)
        let paper = Self.pixel(dark, x: 3, y: 5)
        let highlight = Self.pixel(dark, x: 16, y: 5)
        // Same read path for the theme color, so any color space shift
        // cancels out.
        let swatch = NSImage(size: NSSize(width: 1, height: 1))
        swatch.lockFocus()
        paperColor.setFill()
        NSRect(x: 0, y: 0, width: 1, height: 1).fill()
        swatch.unlockFocus()
        let expected = Self.pixel(swatch, x: 0, y: 0)

        // Paper takes the theme color, not pure black.
        XCTAssertEqual(paper?.redComponent ?? 0, expected?.redComponent ?? 0, accuracy: 0.03)
        XCTAssertEqual(paper?.greenComponent ?? 0, expected?.greenComponent ?? 0, accuracy: 0.03)
        XCTAssertEqual(paper?.blueComponent ?? 0, expected?.blueComponent ?? 0, accuracy: 0.03)

        // The yellow highlight keeps its hue but is dimmed to a dark amber,
        // so the light text on it stays readable.
        let amber = NSImage(size: NSSize(width: 1, height: 1))
        amber.lockFocus()
        NSColor(srgbRed: 0.30, green: 0.30, blue: 0.0, alpha: 1.0).setFill()
        NSRect(x: 0, y: 0, width: 1, height: 1).fill()
        amber.unlockFocus()
        let amberPixel = Self.pixel(amber, x: 0, y: 0)
        XCTAssertEqual(highlight?.redComponent ?? 0, amberPixel?.redComponent ?? 0, accuracy: 0.03)
        XCTAssertEqual(highlight?.greenComponent ?? 0, amberPixel?.greenComponent ?? 0, accuracy: 0.03)
        XCTAssertEqual(highlight?.blueComponent ?? 1, amberPixel?.blueComponent ?? 0, accuracy: 0.03)
    }

    /// Reads one pixel of `image` after drawing it at 1 point = 1 pixel.
    @MainActor
    private static func pixel(_ image: NSImage, x: Int, y: Int) -> NSColor? {
        let width = Int(image.size.width.rounded())
        let height = Int(image.size.height.rounded())
        guard width > 0, height > 0,
              let rep = NSBitmapImageRep(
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
              ),
              let context = NSGraphicsContext(bitmapImageRep: rep)
        else { return nil }
        rep.size = image.size
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = context
        image.draw(in: NSRect(origin: .zero, size: image.size))
        context.flushGraphics()
        NSGraphicsContext.restoreGraphicsState()
        return rep.colorAt(x: x, y: y)?.usingColorSpace(.sRGB)
    }

    @MainActor
    func testPageHighlightDefaultsToBlueAndPersists() {
        UserDefaults.standard.removeObject(forKey: "com.pdfreader.pageHighlightColor.v1")
        let state = PDFReaderState()
        let defaultComponents = state.pageHighlightColor.usingColorSpace(.sRGB)
        XCTAssertNotNil(defaultComponents)
        XCTAssertGreaterThan(defaultComponents?.blueComponent ?? 0, 0.8)
        XCTAssertGreaterThan(defaultComponents?.blueComponent ?? 0, defaultComponents?.redComponent ?? 1)

        state.pageHighlightColor = NSColor(srgbRed: 0.9, green: 0.3, blue: 0.2, alpha: 1.0)
        let reloaded = PDFReaderState().pageHighlightColor.usingColorSpace(.sRGB)
        XCTAssertEqual(reloaded?.redComponent ?? 0, 0.9, accuracy: 0.001)
        XCTAssertEqual(reloaded?.greenComponent ?? 0, 0.3, accuracy: 0.001)
        XCTAssertEqual(reloaded?.blueComponent ?? 0, 0.2, accuracy: 0.001)

        UserDefaults.standard.removeObject(forKey: "com.pdfreader.pageHighlightColor.v1")
    }
}
