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
        XCTAssertTrue(names.contains("Dark Pro"))
        XCTAssertTrue(names.contains("GitHub Light"))
        XCTAssertTrue(names.contains("Solarized Light"))
        XCTAssertTrue(names.contains("One Dark Pro"))
        XCTAssertTrue(names.contains("Dracula"))
        XCTAssertTrue(names.contains("Tokyo Night"))
    }

    @MainActor
    func testAppThemeDarkPagesAndSchemes() {
        XCTAssertFalse(AppTheme.light.invertsPages)
        XCTAssertTrue(AppTheme.dark.invertsPages)
        XCTAssertFalse(AppTheme.monokaiLight.invertsPages)
        XCTAssertTrue(AppTheme.monokaiDark.invertsPages)
        XCTAssertTrue(AppTheme.darkPro.invertsPages)
        XCTAssertEqual(AppTheme.light.preferredColorScheme, .light)
        XCTAssertEqual(AppTheme.dark.preferredColorScheme, .dark)
        XCTAssertNil(AppTheme.system.preferredColorScheme)

        // VS Code inspired themes: light ones keep white pages, dark ones
        // invert pages (and with them the sidebar thumbnails).
        for theme in [AppTheme.githubLight, .solarizedLight] {
            XCTAssertEqual(theme.preferredColorScheme, .light)
            XCTAssertFalse(theme.invertsPages)
        }
        for theme in [AppTheme.oneDarkPro, .dracula, .tokyoNight] {
            XCTAssertEqual(theme.preferredColorScheme, .dark)
            XCTAssertTrue(theme.invertsPages)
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
        // Left half white paper, right half a yellow highlight.
        let source = NSImage(size: NSSize(width: 2, height: 1))
        source.lockFocus()
        NSColor.white.setFill()
        NSRect(x: 0, y: 0, width: 1, height: 1).fill()
        NSColor(srgbRed: 1.0, green: 1.0, blue: 0.0, alpha: 1.0).setFill()
        NSRect(x: 1, y: 0, width: 1, height: 1).fill()
        source.unlockFocus()

        let dark = PageDarkening.darkPage(source)
        let paper = Self.pixel(dark, x: 0, y: 0)
        let highlight = Self.pixel(dark, x: 1, y: 0)

        XCTAssertLessThan(paper?.redComponent ?? 1, 0.1)
        XCTAssertLessThan(paper?.greenComponent ?? 1, 0.1)
        XCTAssertLessThan(paper?.blueComponent ?? 1, 0.1)

        XCTAssertGreaterThan(highlight?.redComponent ?? 0, 0.9)
        XCTAssertGreaterThan(highlight?.greenComponent ?? 0, 0.9)
        XCTAssertLessThan(highlight?.blueComponent ?? 1, 0.1)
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
