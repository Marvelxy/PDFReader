import AppKit
import Foundation
import PDFKit
import PDFReaderKit

/// Headless verification for environments without Xcode (no XCTest).
/// Run with `swift run PDFReaderVerify`. Exits non-zero on any failure.

@MainActor
func check(_ condition: Bool, _ label: String, failures: inout Int) {
    if condition {
        print("PASS: \(label)")
    } else {
        print("FAIL: \(label)")
        failures += 1
    }
}

func colorsClose(_ lhs: NSColor, _ rhs: NSColor) -> Bool {
    guard let a = lhs.usingColorSpace(.sRGB),
          let b = rhs.usingColorSpace(.sRGB)
    else { return lhs == rhs }
    return abs(a.redComponent - b.redComponent) < 0.001
        && abs(a.greenComponent - b.greenComponent) < 0.001
        && abs(a.blueComponent - b.blueComponent) < 0.001
        && abs(a.alphaComponent - b.alphaComponent) < 0.001
}

@MainActor
func pixelColor(_ image: NSImage, x: Int, y: Int) -> NSColor? {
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
func makeSamplePDF(pages: Int) throws -> URL {
    // Draw real text into a CG PDF context so PDFKit's findString works.
    // (Free-text annotation contents are not indexed by findString.)
    let url = FileManager.default.temporaryDirectory
        .appendingPathComponent("PDFReaderVerify-\(UUID().uuidString).pdf")
    var mediaBox = CGRect(x: 0, y: 0, width: 612, height: 792)
    guard let ctx = withUnsafePointer(to: &mediaBox, { mediaBoxPtr in
        CGContext(url as CFURL, mediaBox: mediaBoxPtr, nil)
    }) else {
        throw CocoaError(.fileWriteUnknown)
    }
    for i in 0 ..< pages {
        ctx.beginPDFPage(nil as CFDictionary?)
        let gfx = NSGraphicsContext(cgContext: ctx, flipped: false)
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = gfx
        let str = NSAttributedString(
            string: "Hello PDFReader page \(i + 1)",
            attributes: [
                .font: NSFont.systemFont(ofSize: 24),
                .foregroundColor: NSColor.black,
            ]
        )
        str.draw(at: NSPoint(x: 72, y: 650))
        NSGraphicsContext.restoreGraphicsState()
        ctx.endPDFPage()
    }
    ctx.closePDF()

    // Add an outline so the Contents tab has something to show.
    if let doc = PDFDocument(url: url) {
        let root = PDFOutline()
        doc.outlineRoot = root
        for i in 0 ..< pages {
            if let page = doc.page(at: i) {
                let dest = PDFDestination(page: page, at: NSPoint(x: 0, y: 0))
                let child = PDFOutline()
                child.label = "Chapter \(i + 1)"
                child.destination = dest
                root.insertChild(child, at: root.numberOfChildren)
            }
        }
        doc.write(to: url)
    }
    return url
}

/// A page with one line of text under a yellow highlight, for comparing a
/// light and a dark render of the same page.
@MainActor
func makeHighlightedPDF() throws -> URL {
    let url = FileManager.default.temporaryDirectory
        .appendingPathComponent("PDFReaderVerify-highlight-\(UUID().uuidString).pdf")
    var mediaBox = CGRect(x: 0, y: 0, width: 612, height: 792)
    guard let ctx = withUnsafePointer(to: &mediaBox, { CGContext(url as CFURL, mediaBox: $0, nil) })
    else { throw CocoaError(.fileWriteUnknown) }
    ctx.beginPDFPage(nil as CFDictionary?)
    let gfx = NSGraphicsContext(cgContext: ctx, flipped: false)
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = gfx
    NSAttributedString(
        string: "Highlighted line for the colour flip check.",
        attributes: [
            .font: NSFont.systemFont(ofSize: 20),
            .foregroundColor: NSColor.black,
        ]
    ).draw(at: NSPoint(x: 60, y: 600))
    NSGraphicsContext.restoreGraphicsState()
    ctx.endPDFPage()
    ctx.closePDF()

    guard let doc = PDFDocument(url: url), let page = doc.page(at: 0) else { return url }
    let highlight = PDFAnnotation(
        bounds: NSRect(x: 55, y: 596, width: 500, height: 30),
        forType: .highlight,
        withProperties: nil
    )
    highlight.color = NSColor(srgbRed: 1, green: 1, blue: 0, alpha: 1)
    page.addAnnotation(highlight)
    doc.write(to: url)
    return url
}

/// Draws one page onto white paper, the way the viewer renders it.
@MainActor
func renderPageImage(_ page: PDFPage, size: NSSize) -> NSImage {
    let image = NSImage(size: size)
    image.lockFocus()
    NSColor.white.setFill()
    NSRect(origin: .zero, size: size).fill()
    if let cg = NSGraphicsContext.current?.cgContext {
        page.draw(with: .mediaBox, to: cg)
    }
    image.unlockFocus()
    return image
}

struct PixelBuffer {
    var bytes: [UInt8] = []
    var width = 0
    var height = 0
    var bytesPerRow = 0
}

/// Reads an image as 1 point = 1 pixel RGBA bytes.
@MainActor
func pixelBuffer(_ image: NSImage) -> PixelBuffer {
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
    else { return PixelBuffer() }
    rep.size = image.size
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = context
    image.draw(in: NSRect(origin: .zero, size: image.size))
    context.flushGraphics()
    NSGraphicsContext.restoreGraphicsState()
    guard let data = rep.bitmapData else { return PixelBuffer() }
    let count = rep.bytesPerRow * height
    return PixelBuffer(
        bytes: Array(UnsafeBufferPointer(start: data, count: count)),
        width: width,
        height: height,
        bytesPerRow: rep.bytesPerRow
    )
}

@MainActor
func run() async -> Int {
    var failures = 0

    check(HighlightColor.presets.count == 9, "nine preset highlight colors", failures: &failures)
    check(
        Set(HighlightColor.presets.map { $0.displayName }).count == 9,
        "preset color names are distinct",
        failures: &failures
    )
    check(!HighlightColor.presets.contains(.custom), "custom is not a preset", failures: &failures)
    // Custom color resolves for painting and survives reload.
    UserDefaults.standard.removeObject(forKey: "com.pdfreader.highlightColor.v1")
    UserDefaults.standard.removeObject(forKey: "com.pdfreader.highlightCustomColor.v1")
    do {
        let customState = PDFReaderState()
        customState.highlightColor = .custom
        customState.customHighlightColor = NSColor.magenta
        check(customState.resolvedHighlightNSColor == NSColor.magenta, "custom color resolves", failures: &failures)
        let reloadedPrefs = PDFReaderState()
        check(reloadedPrefs.highlightColor == .custom, "highlight choice persists", failures: &failures)
        check(reloadedPrefs.resolvedHighlightNSColor == NSColor.magenta, "custom color persists", failures: &failures)
    }
    UserDefaults.standard.removeObject(forKey: "com.pdfreader.highlightColor.v1")
    UserDefaults.standard.removeObject(forKey: "com.pdfreader.highlightCustomColor.v1")
    // Favorites rotation: toggle, cycle with wrap, last-one guard, persist.
    UserDefaults.standard.removeObject(forKey: "com.pdfreader.highlightFavorites.v1")
    do {
        let fav = PDFReaderState()
        check(fav.favoriteColors == [.yellow, .green, .pink], "default rotation is yellow/green/pink", failures: &failures)
        fav.toggleFavorite(.red)
        check(fav.favoriteColors == [.yellow, .green, .pink, .red], "toggle adds to rotation", failures: &failures)
        fav.toggleFavorite(.green)
        check(!fav.favoriteColors.contains(.green), "toggle removes from rotation", failures: &failures)
        fav.highlightColor = .yellow
        fav.cycleHighlightColor()
        check(fav.highlightColor == .pink, "cycle advances rotation", failures: &failures)
        fav.cycleHighlightColor()
        check(fav.highlightColor == .red, "cycle continues rotation", failures: &failures)
        fav.cycleHighlightColor()
        check(fav.highlightColor == .yellow, "cycle wraps rotation", failures: &failures)
        fav.highlightColor = .blue
        fav.cycleHighlightColor()
        check(fav.highlightColor == .yellow, "cycle from outside jumps to first", failures: &failures)
        let solo = PDFReaderState()
        solo.favoriteColors = [.teal]
        solo.toggleFavorite(.teal)
        check(solo.favoriteColors == [.teal], "rotation keeps last color", failures: &failures)
        fav.favoriteColors = [.blue, .custom]
        check(PDFReaderState().favoriteColors == [.blue, .custom], "rotation persists", failures: &failures)
    }
    UserDefaults.standard.removeObject(forKey: "com.pdfreader.highlightFavorites.v1")
    // Recents: newest-first, bump-on-reopen, cap, persist, clear.
    UserDefaults.standard.removeObject(forKey: "com.pdfreader.recentFiles.v1")
    do {
        let recents = RecentFilesStore()
        check(recents.items.isEmpty, "recents start empty", failures: &failures)
        let fileA = URL(fileURLWithPath: "/tmp/a.pdf")
        let fileB = URL(fileURLWithPath: "/tmp/b.pdf")
        recents.record(fileA)
        recents.record(fileB)
        check(recents.items.map(\.url) == [fileB, fileA], "recents newest first", failures: &failures)
        recents.record(fileA)
        check(recents.items.map(\.url) == [fileA, fileB], "reopen bumps to top without dupes", failures: &failures)
        for i in 0 ..< 12 {
            recents.record(URL(fileURLWithPath: "/tmp/f\(i).pdf"))
        }
        check(recents.items.count == 10, "recents capped at 10", failures: &failures)
        check(recents.items.first?.name == "f11.pdf", "cap keeps newest", failures: &failures)
        check(RecentFilesStore().items.count == 10, "recents persist", failures: &failures)
        recents.remove(URL(fileURLWithPath: "/tmp/f11.pdf"))
        check(!recents.items.map(\.name).contains("f11.pdf"), "remove drops file", failures: &failures)
        recents.clear()
        check(recents.items.isEmpty && RecentFilesStore().items.isEmpty, "clear empties recents", failures: &failures)
        // Age labels never show seconds ("1 min ago", not "1 min, 14 secs").
        let now = Date()
        check(RecentFile.ageDescription(for: now.addingTimeInterval(-10), now: now) == "Just now", "age just now", failures: &failures)
        check(RecentFile.ageDescription(for: now.addingTimeInterval(-90), now: now) == "1 min ago", "age minutes", failures: &failures)
        check(RecentFile.ageDescription(for: now.addingTimeInterval(-(5 * 60 + 30)), now: now) == "5 min ago", "age drops seconds", failures: &failures)
        check(RecentFile.ageDescription(for: now.addingTimeInterval(-3_600), now: now) == "1 hr ago", "age hours", failures: &failures)
        check(RecentFile.ageDescription(for: now.addingTimeInterval(-86_400), now: now) == "1 day ago", "age days", failures: &failures)
        let oldAge = RecentFile.ageDescription(for: now.addingTimeInterval(-10 * 86_400), now: now)
        check(!oldAge.contains("sec") && !oldAge.contains("ago"), "old files show calendar date", failures: &failures)
    }
    UserDefaults.standard.removeObject(forKey: "com.pdfreader.recentFiles.v1")
    check(
        AnnotationMode.allCases.map { $0.rawValue }.contains("highlight"),
        "annotation modes include highlight",
        failures: &failures
    )
    check(
        Set(ReadingLayout.allCases.map { $0.pdfDisplayMode.rawValue }).count == ReadingLayout.allCases.count,
        "reading layouts map to distinct PDFKit display modes",
        failures: &failures
    )
    // VS Code inspired themes: light ones keep white pages, dark ones use a
    // dark paper color (and with it the sidebar thumbnails).
    do {
        let light = AppTheme.allCases.filter { $0.preferredColorScheme == .light }
        let dark = AppTheme.allCases.filter { $0.preferredColorScheme == .dark }
        check(!light.isEmpty && light.allSatisfy { $0.darkPaper == nil }, "light themes keep pages white", failures: &failures)
        check(!dark.isEmpty && dark.allSatisfy { $0.darkPaper != nil }, "dark themes use dark pages and thumbnails", failures: &failures)
        check(Set(AppTheme.allCases.map { $0.displayName }).count == AppTheme.allCases.count, "theme names are unique", failures: &failures)
    }
    // Dark-theme thumbnails: paper goes dark, annotation colors stay.
    do {
        // 20x10 points, white paper left, yellow highlight right. Sample
        // the interior so no neighbour color bleeds into the pixel.
        let source = NSImage(size: NSSize(width: 20, height: 10))
        source.lockFocus()
        NSColor.white.setFill()
        NSRect(x: 0, y: 0, width: 10, height: 10).fill()
        NSColor(srgbRed: 1.0, green: 1.0, blue: 0.0, alpha: 1.0).setFill()
        NSRect(x: 10, y: 0, width: 10, height: 10).fill()
        source.unlockFocus()

        let paperColor = AppTheme.tokyoNight.darkPaper ?? NSColor.black
        let dark = PageDarkening.darkPage(source, paper: paperColor)
        let paper = pixelColor(dark, x: 3, y: 5)
        let highlight = pixelColor(dark, x: 16, y: 5)
        // Fill the same read path with the theme color, so any color space
        // shift cancels out.
        let swatch = NSImage(size: NSSize(width: 1, height: 1))
        swatch.lockFocus()
        paperColor.setFill()
        NSRect(x: 0, y: 0, width: 1, height: 1).fill()
        swatch.unlockFocus()
        let expected = pixelColor(swatch, x: 0, y: 0) ?? NSColor.black
        check(
            abs((paper?.redComponent ?? 1) - expected.redComponent) < 0.03
                && abs((paper?.greenComponent ?? 1) - expected.greenComponent) < 0.03
                && abs((paper?.blueComponent ?? 1) - expected.blueComponent) < 0.03,
            "dark thumbnail uses the theme paper color",
            failures: &failures
        )
        // A bright yellow highlight is dimmed to a dark amber, so the light
        // text drawn on top of it stays readable.
        let amber = NSImage(size: NSSize(width: 1, height: 1))
        amber.lockFocus()
        NSColor(srgbRed: 0.30, green: 0.30, blue: 0.0, alpha: 1.0).setFill()
        NSRect(x: 0, y: 0, width: 1, height: 1).fill()
        amber.unlockFocus()
        let amberPixel = pixelColor(amber, x: 0, y: 0) ?? NSColor.black
        check(
            abs((highlight?.redComponent ?? 0) - amberPixel.redComponent) < 0.03
                && abs((highlight?.greenComponent ?? 0) - amberPixel.greenComponent) < 0.03
                && abs((highlight?.blueComponent ?? 1) - amberPixel.blueComponent) < 0.03,
            "dark thumbnail dims highlights to keep text readable",
            failures: &failures
        )
    }
    // Light and dark renders of the same highlighted page. The viewer
    // darkens each rendered page with PageDarkening, so comparing the two
    // images catches a colour flip (yellow -> blue) without a screen.
    do {
        let url = try makeHighlightedPDF()
        defer { try? FileManager.default.removeItem(at: url) }
        if let doc = PDFDocument(url: url),
           let page = doc.page(at: 0),
           let paper = AppTheme.tokyoNight.darkPaper {
            let size = NSSize(width: 612, height: 792)
            let lightImage = renderPageImage(page, size: size)
            let darkImage = PageDarkening.darkPage(lightImage, paper: paper)
            let light = pixelBuffer(lightImage)
            let dark = pixelBuffer(darkImage)
            var yellow = 0
            var flipped = 0
            var yellowKept = 0
            var paperPixels = 0
            var paperDark = 0
            var inkPixels = 0
            var inkLight = 0
            if light.width > 0, light.width == dark.width, light.height == dark.height {
                for y in 0 ..< light.height {
                    for x in 0 ..< light.width {
                        let i = y * light.bytesPerRow + x * 4
                        let lr = Int(light.bytes[i])
                        let lg = Int(light.bytes[i + 1])
                        let lb = Int(light.bytes[i + 2])
                        let dr = Int(dark.bytes[i])
                        let dg = Int(dark.bytes[i + 1])
                        let db = Int(dark.bytes[i + 2])
                        if lr > 200, lg > 200, lb < 120 {
                            yellow += 1
                            if db > dr, db > dg { flipped += 1 }
                            if dr > 40, dg > 40, dg > db + 30, dr > db + 30 { yellowKept += 1 }
                        } else if lr > 250, lg > 250, lb > 250 {
                            paperPixels += 1
                            if dr + dg + db < 250 { paperDark += 1 }
                        } else if lr < 40, lg < 40, lb < 40 {
                            inkPixels += 1
                            if dr > 180, dg > 180, db > 180 { inkLight += 1 }
                        }
                    }
                }
                check(yellow > 2000, "highlight page renders a yellow band", failures: &failures)
                check(
                    flipped == 0,
                    "dark render flips no highlight pixel to blue",
                    failures: &failures
                )
                check(
                    yellow > 0 && yellowKept * 10 >= yellow * 9,
                    "dark render keeps the highlight yellow",
                    failures: &failures
                )
                check(
                    paperPixels > 10000 && paperDark * 10 >= paperPixels * 9,
                    "dark render turns the paper dark",
                    failures: &failures
                )
                check(
                    inkPixels > 200 && inkLight * 10 >= inkPixels * 9,
                    "dark render keeps the text light",
                    failures: &failures
                )
            } else {
                print("FAIL: light and dark renders have different sizes")
                failures += 1
            }
        } else {
            print("FAIL: highlighted page did not render")
            failures += 1
        }
    } catch {
        print("FAIL: highlighted page setup threw \(error)")
        failures += 1
    }

    // Reading progress: first page is 0%, last page is 100%.
    do {
        let progress = PDFReaderState()
        check(progress.readingPercentage == 0, "reading percentage empty is 0", failures: &failures)
        progress.pageCount = 4
        progress.currentPageIndex = 0
        check(progress.readingPercentage == 0, "reading percentage starts at 0", failures: &failures)
        progress.currentPageIndex = 1
        check(progress.readingPercentage == 33, "reading percentage interpolates", failures: &failures)
        progress.currentPageIndex = 3
        check(progress.readingPercentage == 100, "reading percentage reaches 100", failures: &failures)
    }
    // Page highlight: blue by default, persisted after a change.
    UserDefaults.standard.removeObject(forKey: "com.pdfreader.pageHighlightColor.v1")
    do {
        let hl = PDFReaderState()
        let c = hl.pageHighlightColor.usingColorSpace(.sRGB)
        check(
            (c?.blueComponent ?? 0) > 0.8 && (c?.blueComponent ?? 0) > (c?.redComponent ?? 1),
            "page highlight defaults to blue",
            failures: &failures
        )
        hl.pageHighlightColor = NSColor(srgbRed: 0.9, green: 0.3, blue: 0.2, alpha: 1.0)
        let reloaded = PDFReaderState().pageHighlightColor.usingColorSpace(.sRGB)
        check(abs((reloaded?.redComponent ?? 0) - 0.9) < 0.001, "page highlight color persists", failures: &failures)
    }
    UserDefaults.standard.removeObject(forKey: "com.pdfreader.pageHighlightColor.v1")

    UserDefaults.standard.removeObject(forKey: "com.pdfreader.bookmarks.v1")
    let store = BookmarkStore()
    store.toggle(fileName: "a.pdf", pageIndex: 2)
    check(store.isBookmarked(fileName: "a.pdf", pageIndex: 2), "bookmark toggle adds", failures: &failures)
    check(BookmarkStore().isBookmarked(fileName: "a.pdf", pageIndex: 2), "bookmark persists", failures: &failures)
    store.toggle(fileName: "a.pdf", pageIndex: 2)
    check(!store.isBookmarked(fileName: "a.pdf", pageIndex: 2), "bookmark toggle removes", failures: &failures)
    UserDefaults.standard.removeObject(forKey: "com.pdfreader.bookmarks.v1")

    // Library shelves: opened books default to Currently Reading, rows
    // expose progress, and moving a book persists its section.
    UserDefaults.standard.removeObject(forKey: "com.pdfreader.library.v1")
    do {
        let library = LibraryStore()
        let bookA = URL(fileURLWithPath: "/tmp/verify-library-a.pdf")
        let bookB = URL(fileURLWithPath: "/tmp/verify-library-b.pdf")
        library.record(url: bookA, progress: 0.25)
        library.record(url: bookB, progress: 1.0)
        check(library.books(in: .currentlyReading).count == 2, "library adds opened books", failures: &failures)
        check(
            library.books(in: .currentlyReading).first { $0.url == bookA }?.percentage == 25,
            "library shows reading percentage",
            failures: &failures
        )
        library.move(bookA, to: .wantToRead)
        library.move(bookB, to: .finished)
        check(
            library.books(in: .wantToRead).contains { $0.url == bookA },
            "library moves book to want to read",
            failures: &failures
        )
        check(
            library.books(in: .finished).contains { $0.url == bookB },
            "library moves book to finished",
            failures: &failures
        )
        let reloaded = LibraryStore()
        check(
            reloaded.books(in: .wantToRead).first?.percentage == 25,
            "library persists section and progress",
            failures: &failures
        )
    }
    UserDefaults.standard.removeObject(forKey: "com.pdfreader.library.v1")

    let bad = PDFReaderState()
    check(!bad.open(url: URL(fileURLWithPath: "/nonexistent/missing.pdf")), "invalid URL fails gracefully", failures: &failures)

    do {
        let url = try makeSamplePDF(pages: 3)
        defer { try? FileManager.default.removeItem(at: url) }
        let state = PDFReaderState()
        check(state.open(url: url), "generated PDF opens", failures: &failures)
        check(state.pageCount == 3, "page count is 3", failures: &failures)
        check(!state.outlineNodes.isEmpty, "outline parsed", failures: &failures)
        state.goToPage(index: 99, viaView: false)
        check(state.currentPageIndex == 2, "page navigation clamps high", failures: &failures)
        state.goToPage(index: -1, viaView: false)
        check(state.currentPageIndex == 0, "page navigation clamps low", failures: &failures)
        // A recreated PDFView (e.g. after visiting the Library) must seed
        // navigation from the current page instead of page 0.
        state.pendingNavigationPageIndex = nil
        state.goToPage(index: 2, viaView: false)
        state.restoreCapturedLocationIfNeeded()
        check(
            state.pendingNavigationPageIndex == 2,
            "recreated view restores current page",
            failures: &failures
        )
        state.pendingNavigationPageIndex = nil
        state.searchQuery = "Hello PDFReader"
        state.runSearch()
        check(!state.searchHits.isEmpty, "search finds generated text", failures: &failures)
        // Highlight regression: a real-text selection must produce an
        // annotation; an empty selection must prompt, not apply.
        state.annotationMode = .highlight
        let panel = PDFView()
        panel.document = state.document
        state.pdfView = panel
        if let first = state.searchHits.first {
            panel.currentSelection = first.selection
            let rowsBefore = state.annotationRows.count
            state.annotateCurrentSelection()
            check(state.annotationRows.count > rowsBefore, "highlight applies to text selection", failures: &failures)
        } else {
            print("FAIL: no hit available to highlight")
            failures += 1
        }
        panel.currentSelection = nil
        let rowsBeforeEmpty = state.annotationRows.count
        state.annotateCurrentSelection()
        check(state.annotationRows.count == rowsBeforeEmpty, "empty selection adds no annotation", failures: &failures)
        check(state.statusMessage.contains("Select some text"), "empty selection prompts for text", failures: &failures)
        // Auto-annotate: a settled selection applies on its own (0.5s debounce).
        if let auto = state.searchHits.first {
            panel.currentSelection = auto.selection
            let autoBefore = state.annotationRows.count
            state.handleSelectionChange()
            try? await Task.sleep(nanoseconds: 700_000_000)
            check(state.annotationRows.count > autoBefore, "selection change auto-applies highlight", failures: &failures)
            check(panel.currentSelection == nil, "auto-apply clears the selection", failures: &failures)
        } else {
            print("FAIL: no hit available to auto-annotate")
            failures += 1
        }
        // Picking a tool with text selected applies immediately.
        if let switched = state.searchHits.first {
            panel.currentSelection = switched.selection
            state.annotationMode = .underline
            let switchBefore = state.annotationRows.count
            state.applyToCurrentSelectionIfPresent()
            check(state.annotationRows.count > switchBefore, "tool switch applies to existing selection", failures: &failures)
        } else {
            print("FAIL: no hit available for tool-switch check")
            failures += 1
        }
        // Auto-advance: every applied highlight moves to the next rotation color.
        state.favoriteColors = [.yellow, .pink]
        state.annotationMode = .highlight
        state.highlightColor = .yellow
        if let adv = state.searchHits.first {
            panel.currentSelection = adv.selection
            let advBefore = state.annotationRows.count
            state.handleSelectionChange()
            try? await Task.sleep(nanoseconds: 700_000_000)
            check(state.annotationRows.count > advBefore, "auto highlight applies for advance", failures: &failures)
            check(state.highlightColor == .pink, "color advances after highlight", failures: &failures)
            check(state.statusMessage.contains("Next up: Pink"), "status names next color", failures: &failures)
            panel.currentSelection = adv.selection
            state.handleSelectionChange()
            try? await Task.sleep(nanoseconds: 700_000_000)
            check(state.highlightColor == .yellow, "advance wraps rotation", failures: &failures)
        } else {
            print("FAIL: no hit available for advance checks")
            failures += 1
        }
        // No advance when nothing applied; none with a single favorite.
        state.highlightColor = .pink
        panel.currentSelection = nil
        state.annotateCurrentSelection()
        check(state.highlightColor == .pink, "no advance without selection", failures: &failures)
        state.favoriteColors = [.teal]
        state.highlightColor = .teal
        if let adv2 = state.searchHits.first {
            let soloBefore = state.annotationRows.count
            panel.currentSelection = adv2.selection
            state.handleSelectionChange()
            try? await Task.sleep(nanoseconds: 700_000_000)
            check(state.annotationRows.count > soloBefore, "single favorite still applies", failures: &failures)
            check(state.highlightColor == .teal, "single favorite does not advance", failures: &failures)
            check(!state.statusMessage.contains("Next up"), "no next-up with single favorite", failures: &failures)
        } else {
            print("FAIL: no hit available for single-favorite check")
            failures += 1
        }
        // The suppression flag in focusCurrentHit relies on PDFView posting
        // selection changes synchronously — prove that assumption headless.
        final class FiredBox: @unchecked Sendable { var fired = false }
        let firedBox = FiredBox()
        let token = NotificationCenter.default.addObserver(
            forName: NSNotification.Name.PDFViewSelectionChanged,
            object: panel,
            queue: nil
        ) { _ in firedBox.fired = true }
        panel.currentSelection = state.searchHits.first?.selection
        check(firedBox.fired, "selection change posts synchronously", failures: &failures)
        NotificationCenter.default.removeObserver(token)
        // Focusing a search hit must NOT auto-annotate, neither at once
        // nor after the debounce window (would reveal async delivery).
        let focusBefore = state.annotationRows.count
        state.searchQuery = "Hello PDFReader"
        state.runSearch()
        check(state.annotationRows.count == focusBefore, "search focus does not auto-annotate", failures: &failures)
        try? await Task.sleep(nanoseconds: 800_000_000)
        check(state.annotationRows.count == focusBefore, "search focus stays un-annotated", failures: &failures)
        // Undo / redo round-trip for add and remove.
        if let undoHit = state.searchHits.first {
            panel.currentSelection = undoHit.selection
            state.annotationMode = .highlight
            let undoBase = state.annotationRows.count
            state.annotateCurrentSelection()
            let undoTop = state.annotationRows.count
            check(undoTop > undoBase && state.canUndo, "annotate is undoable", failures: &failures)
            state.undo()
            check(state.annotationRows.count == undoBase, "undo removes added annotation", failures: &failures)
            check(state.canRedo, "can redo after undo", failures: &failures)
            state.redo()
            check(state.annotationRows.count == undoTop, "redo restores annotation", failures: &failures)
            if let row = state.annotationRows.first {
                state.removeAnnotation(row)
                check(state.annotationRows.count == undoTop - 1, "remove drops annotation", failures: &failures)
                state.undo()
                check(state.annotationRows.count == undoTop, "undo restores removed annotation", failures: &failures)
                state.redo()
                check(state.annotationRows.count == undoTop - 1, "redo re-removes annotation", failures: &failures)
            } else {
                print("FAIL: no annotation row to remove")
                failures += 1
            }
        } else {
            print("FAIL: no hit available for undo checks")
            failures += 1
        }
        // Recoloring an existing annotation is undoable and persists on save.
        if let row = state.annotationRows.first {
            let before = row.annotation.color
            state.setAnnotationColor(HighlightColor.blue, for: row)
            check(
                colorsClose(row.annotation.color, HighlightColor.blue.nsColor),
                "recolor changes annotation color",
                failures: &failures
            )
            state.undo()
            check(colorsClose(row.annotation.color, before), "undo restores annotation color", failures: &failures)
            state.redo()
            check(
                colorsClose(row.annotation.color, HighlightColor.blue.nsColor),
                "redo reapplies annotation color",
                failures: &failures
            )
        } else {
            print("FAIL: no annotation row to recolor")
            failures += 1
        }
        // Click-to-recolor: hit-testing an editable annotation opens the
        // editor anchored at it; clicking the same annotation again is
        // deduped so the popover does not thrash.
        panel.frame = NSRect(x: 0, y: 0, width: 612, height: 792)
        panel.autoScales = true
        panel.layoutSubtreeIfNeeded()
        if let row = state.annotationRows.first(where: { PDFReaderState.isEditableAnnotation($0.annotation) }) {
            state.dismissAnnotationColorEditor()
            state.handleAnnotationClick(row.annotation, in: panel)
            if let target = state.annotationColorTarget {
                check(target.annotation === row.annotation, "click sets annotation color target", failures: &failures)
                check(target.pageIndex == row.pageIndex, "click target page index", failures: &failures)
                check(target.anchor.x.isFinite && target.anchor.y.isFinite, "click anchor is finite", failures: &failures)
            } else {
                print("FAIL: click did not set annotation color target")
                failures += 1
            }
            let targetID = state.annotationColorTarget?.id
            state.handleAnnotationClick(row.annotation, in: panel)
            check(state.annotationColorTarget?.id == targetID, "same annotation click is deduped", failures: &failures)
            state.dismissAnnotationColorEditor()
            check(state.annotationColorTarget == nil, "dismiss clears annotation color target", failures: &failures)
        } else {
            print("FAIL: no editable annotation for click target")
            failures += 1
        }
        // Printing prepares a job when a document is open and nothing otherwise.
        check(state.makePrintOperation() != nil, "print operation is available", failures: &failures)
        check(PDFReaderState().makePrintOperation() == nil, "print without a document yields no operation", failures: &failures)
        // The open path only materializes pages that have an `/Annots`
        // entry, so make sure an annotation on a later page survives reopen.
        if let lastPage = state.document?.page(at: 2) {
            let note = PDFAnnotation(
                bounds: NSRect(x: 40, y: 40, width: 24, height: 24),
                forType: .text,
                withProperties: nil
            )
            note.contents = "Last page note"
            lastPage.addAnnotation(note)
            state.refreshAnnotations()
        }
        // Save writes annotations back into the opened file.
        check(state.save(), "save writes back to file", failures: &failures)
        let reopenedFile = PDFReaderState()
        check(reopenedFile.open(url: url), "reopens saved file", failures: &failures)
        check(!reopenedFile.annotationRows.isEmpty, "saved annotations persist on disk", failures: &failures)
        check(
            reopenedFile.annotationRows.contains { $0.pageIndex == 2 },
            "annotations on later pages persist on disk",
            failures: &failures
        )
        check(
            reopenedFile.annotationRows.contains { colorsClose($0.annotation.color, HighlightColor.blue.nsColor) },
            "saved annotation color persists",
            failures: &failures
        )
        check(!PDFReaderState().save(), "save with no document fails gracefully", failures: &failures)
        state.clearSearch()
        check(state.searchHits.isEmpty, "clear search empties hits", failures: &failures)
    } catch {
        print("FAIL: sample PDF setup threw \(error)")
        failures += 1
    }

    return failures
}

let failures = await run()
if failures > 0 {
    print("\(failures) check(s) FAILED")
    exit(1)
} else {
    print("All PDFReaderVerify checks passed.")
}
