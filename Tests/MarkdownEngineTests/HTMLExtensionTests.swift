//
//  HTMLExtensionTests.swift
//  MarkdownEngineTests
//
//  README HTML renders natively while the source stays as written: tags
//  hide, what they hold takes their style, images and tables draw as
//  blocks, and the selection shows an element's source again.
//

import AppKit
import SwiftUI
import Testing
@testable import MarkdownEngine

@MainActor
@Suite("HTML extension")
struct HTMLExtensionTests {
    private struct Images: EmbeddedImageProvider {
        func image(for reference: EmbeddedImageRequest) -> NSImage? {
            guard reference.name == "docs/icon.png" else { return nil }

            return NSImage(size: NSSize(width: 256, height: 256))
        }

        func fingerprint() -> AnyHashable { 0 }
    }

    @Test func sourceAndImageDimensionsSurviveEditingAndUndo() {
        let source = """
        <p align="center"><img src="docs/icon.png" width="128" height="128"></p>

        Text.
        """
        let (coordinator, editor) = makeEditor(source)
        let sourceRange = (source as NSString).range(of: "<p")
        let size = editor.textStorage?.attribute(.latexBounds, at: sourceRange.location, effectiveRange: nil) as? NSValue
        let paragraph = editor.textStorage?.attribute(.paragraphStyle, at: sourceRange.location, effectiveRange: nil) as? NSParagraphStyle
        #expect(size?.rectValue.size == NSSize(width: 128, height: 128))
        #expect(paragraph?.alignment == .center)
        #expect(editor.string == source)

        let width = (source as NSString).range(of: "128")
        editor.setSelectedRange(width)
        #expect(editor.textStorage?.attribute(.latexBounds, at: sourceRange.location, effectiveRange: nil) == nil)
        editor.insertText("96", replacementRange: width)
        #expect(coordinator.lastComputedStorage == source.replacingOccurrences(of: "width=\"128\"", with: "width=\"96\""))
        editor.undoManager?.undo()
        #expect(editor.string == source)
        // AppKit's headless undo can skip its delegate notification.
        if coordinator.lastComputedStorage != editor.string { editor.didChangeText() }
        #expect(coordinator.lastComputedStorage == source)
    }

    @Test func collapsedHeaderImageClearsAndExcludesSpellingMarks() {
        let source = """
        <p align="center"><img src="docs/icon.png" width="128" height="128"></p>

        Mispelled prose.
        """
        let (coordinator, editor) = makeEditor(source)
        let filename = (source as NSString).range(of: "icon.png")
        let prose = (source as NSString).range(of: "Mispelled")
        let spellingState = editor.textStorage?.attribute(.spellingState, at: filename.location, effectiveRange: nil) as? Int
        #expect(spellingState == 0)
        #expect(coordinator.isInsideSpellcheckSuppressedToken(range: filename, in: source))
        #expect(!coordinator.isInsideSpellcheckSuppressedToken(range: prose, in: source))
    }

    @Test func caretRevealsAndRecollapsesDetails() {
        let source = """
        Start.

        <details>
        <summary>Setup</summary>

        **Body** with <kbd>Tab</kbd>.

        </details>

        End.
        """
        let (coordinator, editor) = makeEditor(source)
        let body = (source as NSString).range(of: "Body")
        let key = (source as NSString).range(of: "<kbd>")
        let initialBounds = editor.textStorage?.attribute(.paragraphStyle, at: body.location, effectiveRange: nil) as? NSParagraphStyle
        #expect(initialBounds?.maximumLineHeight == 0.1)

        editor.setSelectedRange(NSRange(location: key.location + 1, length: 0))
        let revealedBounds = editor.textStorage?.attribute(.paragraphStyle, at: body.location, effectiveRange: nil) as? NSParagraphStyle
        let revealedFont = editor.textStorage?.attribute(.font, at: key.location, effectiveRange: nil) as? NSFont
        #expect(revealedBounds?.maximumLineHeight != 0.1)
        #expect(revealedFont?.pointSize == 14)

        editor.setSelectedRange(NSRange(location: source.utf16.count - 1, length: 0))
        let recollapsedBounds = editor.textStorage?.attribute(.paragraphStyle, at: body.location, effectiveRange: nil) as? NSParagraphStyle
        #expect(recollapsedBounds?.maximumLineHeight == 0.1)
        #expect(coordinator.lastComputedStorage == source)
    }

    @Test func codeAndEscapesStayLiteral() {
        let source = """
        `<kbd>literal</kbd>`, \\<sup>escaped</sup>, and H<sub>2</sub>O.

        ```html
        <img src="docs/icon.png">
        ```
        """
        let tokens = MarkdownTokenizer.parseTokensViaAST(in: source)
        let document = HTMLScan(source as NSString, tokens: tokens, claimed: [])
        #expect(document.images.isEmpty)
        #expect(document.textElements.map(\.open.name) == ["sub"])
    }

    @Test func htmlHeadingsUseMarkdownHeadingSizes() {
        let htmlHeadings = (1...6).map { "<h\($0) align='center'>HTML level \($0)</h\($0)>" }
        let markdownHeadings = (1...6).map { String(repeating: "#", count: $0) + " Markdown level \($0)" }
        let source = (htmlHeadings + markdownHeadings).joined(separator: "\n\n")
        let (_, editor) = makeEditor(source)
        let text = source as NSString

        for level in 1...6 {
            let html = text.range(of: "HTML level \(level)")
            let markdown = text.range(of: "Markdown level \(level)")
            let htmlFont = editor.textStorage?.attribute(.font, at: html.location, effectiveRange: nil) as? NSFont
            let markdownFont = editor.textStorage?.attribute(.font, at: markdown.location, effectiveRange: nil) as? NSFont
            let paragraph = editor.textStorage?.attribute(.paragraphStyle, at: html.location, effectiveRange: nil) as? NSParagraphStyle
            #expect(htmlFont?.pointSize == 14 * HeadingStyle.default.fontMultiplier(for: level))
            #expect(htmlFont == markdownFont)
            #expect(paragraph?.alignment == .center)
        }

        let opening = text.range(of: "<h1")
        let hidden = editor.textStorage?.attribute(.foregroundColor, at: opening.location, effectiveRange: nil) as? NSColor
        #expect(hidden == .clear)
        editor.setSelectedRange(NSRange(location: opening.location + 1, length: 0))
        let revealed = editor.textStorage?.attribute(.foregroundColor, at: opening.location, effectiveRange: nil) as? NSColor
        #expect(revealed != .clear)
        #expect(editor.string == source)
    }

    @Test func multilineHeadingAndInlineTagsCompose() {
        let source = """
        <h2>
        <strong><em>Nested</em></strong> <mark>highlight</mark>
        </h2>

        <p align="right"><code>code</code> and <del>removed</del></p>
        """
        let (_, editor) = makeEditor(source)
        let text = source as NSString
        let nested = text.range(of: "Nested")
        let headingFont = editor.textStorage?.attribute(.font, at: nested.location, effectiveRange: nil) as? NSFont
        let opening = editor.textStorage?.attribute(.paragraphStyle, at: 0, effectiveRange: nil) as? NSParagraphStyle
        let highlighted = editor.textStorage?.attribute(.backgroundColor, at: text.range(of: "highlight").location, effectiveRange: nil) as? NSColor
        let struck = editor.textStorage?.attribute(.strikethroughStyle, at: text.range(of: "removed").location, effectiveRange: nil) as? Int
        let paragraph = editor.textStorage?.attribute(.paragraphStyle, at: text.range(of: "<code>").location, effectiveRange: nil) as? NSParagraphStyle
        #expect(headingFont?.pointSize == 21)
        #expect(headingFont?.fontDescriptor.symbolicTraits.contains([.bold, .italic]) == true)
        #expect(opening?.maximumLineHeight == 0.1)
        #expect(highlighted == MarkdownEditorTheme.default.highlightColor)
        #expect(struck == NSUnderlineStyle.single.rawValue)
        #expect(paragraph?.alignment == .right)
        #expect(editor.string == source)
    }

    @Test func linkedImagesStandAsBlocksAndKeepTheirLinks() {
        let stacked = """
        <p align="center">
            <a href="https://example.com">
                <img src="docs/icon.png" width="200">
            </a>
        </p>

        Text.
        """
        let sources = [stacked, "<p align=\"center\"><a href=\"https://example.com\"><img src=\"docs/icon.png\" width=\"200\"></a></p>\n\nText."]

        for source in sources {
            let (_, editor) = makeEditor(source, selection: source.utf16.count)
            let storage = editor.textStorage
            let size = storage?.attribute(.latexBounds, at: 0, effectiveRange: nil) as? NSValue
            let paragraph = storage?.attribute(.paragraphStyle, at: 0, effectiveRange: nil) as? NSParagraphStyle
            #expect(size?.rectValue.size == NSSize(width: 200, height: 200))
            #expect(storage?.attribute(.latexIsBlock, at: 0, effectiveRange: nil) as? Bool == true)
            #expect(paragraph?.alignment == .center)
            #expect(storage?.attribute(.linkDestination, at: 0, effectiveRange: nil) as? String == "https://example.com")
        }

        let inline = "See <a href=\"guide.md\"><img src=\"docs/icon.png\" width=\"200\"></a> here."
        let (_, editor) = makeEditor(inline, selection: inline.utf16.count)
        let image = (inline as NSString).range(of: "<img")
        let size = editor.textStorage?.attribute(.latexBounds, at: image.location, effectiveRange: nil) as? NSValue
        #expect(editor.textStorage?.attribute(.latexIsBlock, at: image.location, effectiveRange: nil) as? Bool == false)
        #expect((size?.rectValue.height ?? 200) < 30)
        #expect(editor.textStorage?.attribute(.linkDestination, at: image.location, effectiveRange: nil) as? String == "guide.md")
    }

    @Test func containersAlignWhatTheyHoldAndHideTheirTags() {
        let source = """
        <div align="center">

        # Title

        <h2>Second</h2>
        <img src="docs/icon.png" width="50%">
        <p align="left">Left</p>
        Tagline

        </div>

        <center>Middle</center>

        Body.
        """
        let (coordinator, editor) = makeEditor(source, selection: source.utf16.count)
        let text = source as NSString

        func alignment(_ marker: String) -> NSTextAlignment? {
            (editor.textStorage?.attribute(.paragraphStyle, at: text.range(of: marker).location, effectiveRange: nil) as? NSParagraphStyle)?.alignment
        }

        func color(_ marker: String) -> NSColor? {
            editor.textStorage?.attribute(.foregroundColor, at: text.range(of: marker).location, effectiveRange: nil) as? NSColor
        }

        for centered in ["# Title", "<h2>", "<img", "Tagline", "Middle"] { #expect(alignment(centered) == .center) }

        #expect(alignment("Left") == .left)
        #expect(alignment("Body.") != .center)
        #expect(color("<div") == .clear)
        #expect(color("<center>") == .clear)

        let title = editor.textStorage?.attribute(.font, at: text.range(of: "Title").location, effectiveRange: nil) as? NSFont
        let image = editor.textStorage?.attribute(.latexBounds, at: text.range(of: "<img").location, effectiveRange: nil) as? NSValue
        // This editor has no layout bridge, so the styler measures against the fallback column.
        let column = editor.configuration.imageEmbed.maxWidth(in: nil)
        #expect((title?.pointSize ?? 0) > 14)
        #expect(image?.rectValue.size == NSSize(width: column / 2, height: column / 2))

        editor.setSelectedRange(NSRange(location: 2, length: 0))
        #expect(color("<div") != .clear)
        #expect(alignment("Tagline") == .center)
        #expect(coordinator.lastComputedStorage == source)
    }

    @Test func aContainerWithOnlyAnImageIsThatImagesBlock() {
        let source = "<div align=\"center\"><img src=\"docs/icon.png\" width=\"64px\"></div>\n\nText."
        let (_, editor) = makeEditor(source, selection: source.utf16.count)
        let size = editor.textStorage?.attribute(.latexBounds, at: 0, effectiveRange: nil) as? NSValue
        let paragraph = editor.textStorage?.attribute(.paragraphStyle, at: 0, effectiveRange: nil) as? NSParagraphStyle
        #expect(size?.rectValue.size == NSSize(width: 64, height: 64))
        #expect(editor.textStorage?.attribute(.latexIsBlock, at: 0, effectiveRange: nil) as? Bool == true)
        #expect(paragraph?.alignment == .center)
    }

    @Test func listItemsMayLeaveOutTheirEndTags() {
        let source = "<ol>\n<li>One\n<li>Two<ul><li>Nested</ul>\n<li>Three\n</ol>\n"
        let parsed = HTMLScan(source as NSString, tokens: [], claimed: [])
        #expect(parsed.lists.count == 1)
        #expect(parsed.lists.first?.items.map(\.marker) == ["1.", "2.", "•", "3."])
        #expect(parsed.lists.first?.items.map(\.depth) == [0, 0, 1, 0])
    }

    @Test func aTableInsideACellStaysInThatCell() {
        let source = "<table><tr><td>Outer <table><tr><td>inner</td></tr></table></td></tr></table>"
        let parsed = HTMLScan(source as NSString, tokens: [], claimed: [])
        #expect(parsed.tables.map(\.range) == [NSRange(location: 0, length: source.utf16.count)])
    }

    @Test func anImageThatHasNotLoadedKeepsItsSourceInView() {
        let source = "<p align=\"center\"><img src=\"missing.png\" alt=\"Logo\"></p>\n\nText."
        let (_, editor) = makeEditor(source, selection: source.utf16.count)
        let image = (source as NSString).range(of: "<img").location
        #expect(editor.textStorage?.attribute(.latexImage, at: 0, effectiveRange: nil) == nil)
        #expect(editor.textStorage?.attribute(.latexImage, at: image, effectiveRange: nil) == nil)
        #expect(editor.textStorage?.attribute(.foregroundColor, at: image, effectiveRange: nil) as? NSColor == MarkdownEditorTheme.default.mutedText)
    }

    @Test func disclosureChevronFollowsTheAppearance() throws {
        let source = "<details>\n<summary>Setup</summary>\n\nBody\n\n</details>\n\nEnd."
        let (_, editor) = makeEditor(source, selection: source.utf16.count)
        let summary = (source as NSString).range(of: "<summary>")
        let chevron = try #require(editor.textStorage?.attribute(.latexImage, at: summary.location, effectiveRange: nil) as? NSImage)

        for (appearance, isLight) in [(NSAppearance.Name.darkAqua, true), (.aqua, false)] {
            let bitmap = try #require(NSBitmapImageRep(
                bitmapDataPlanes: nil, pixelsWide: 32, pixelsHigh: 32, bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true,
                isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0
            ))
            try #require(NSAppearance(named: appearance)).performAsCurrentDrawingAppearance {
                NSGraphicsContext.saveGraphicsState()
                NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: bitmap)
                chevron.draw(in: NSRect(x: 0, y: 0, width: 32, height: 32))
                NSGraphicsContext.restoreGraphicsState()
            }

            var ink = NSColor.clear

            for column in 0..<32 {
                for row in 0..<32 {
                    if let color = bitmap.colorAt(x: column, y: row), color.alphaComponent > ink.alphaComponent { ink = color }
                }
            }

            #expect(ink.alphaComponent > 0)
            #expect((ink.redComponent > 0.5) == isLight)
        }
    }

    @Test func breaksProjectToNewLinesWithoutChangingSource() throws {
        let source = "First<br>Second"
        let (_, editor) = makeEditor(source)
        let manager = try #require(editor.textLayoutManager)
        let content = try #require(manager.textContentManager as? NSTextContentStorage)
        let paragraph = try #require(editor.textContentStorage(content, textParagraphWith: NSRange(location: 0, length: source.utf16.count)))
        #expect(paragraph.attributedString.string == "First<br\u{2028}Second")
        #expect(editor.string == source)

        var lines = 0
        manager.ensureLayout(for: manager.documentRange)
        manager.enumerateTextLayoutFragments(from: manager.documentRange.location, options: [.ensuresLayout]) { fragment in
            lines += fragment.textLineFragments.count
            return true
        }
        #expect(lines == 2)

        editor.setSelectedRange(NSRange(location: 7, length: 0))
        #expect(editor.textContentStorage(content, textParagraphWith: NSRange(location: 0, length: source.utf16.count)) == nil)
        #expect(editor.string == source)
    }

    @Test func commentsHideTheirContentsAndRevealOnSelection() {
        let source = "Start <!-- [inside](https://example.com) --> end"
        let (coordinator, editor) = makeEditor(source)
        let inside = (source as NSString).range(of: "inside")
        let color = editor.textStorage?.attribute(.foregroundColor, at: inside.location, effectiveRange: nil) as? NSColor
        #expect(color == .clear)
        #expect(editor.textStorage?.attribute(.link, at: inside.location, effectiveRange: nil) == nil)
        editor.setSelectedRange(inside)
        let revealed = editor.textStorage?.attribute(.foregroundColor, at: inside.location, effectiveRange: nil) as? NSColor
        #expect(revealed != .clear)
        #expect(coordinator.lastComputedStorage == source)
    }

    @Test func explicitLinksAndNamedAnchorsHaveDestinations() throws {
        let source = """
        <a href="guide.md">Guide</a> <a href="#setup">Setup</a>
        <a name="setup"></a>
        <a href="https://example.com?a=1&amp;b=2">Site</a>
        <a href="javascript:alert(1)">Unsafe</a>
        """
        let (coordinator, editor) = makeEditor(source)
        let text = source as NSString
        let link = text.range(of: "Guide")
        let site = text.range(of: "Site")
        let unsafe = text.range(of: "Unsafe")
        let parsed = try #require(coordinator.parsedDocument(for: source).documentScans.scans.first as? HTMLScan)
        #expect(editor.textStorage?.attribute(.linkDestination, at: link.location, effectiveRange: nil) as? String == "guide.md")
        #expect(editor.textStorage?.attribute(.linkDestination, at: site.location, effectiveRange: nil) as? String == "https://example.com?a=1&b=2")
        #expect(editor.textStorage?.attribute(.link, at: unsafe.location, effectiveRange: nil) == nil)
        #expect(parsed.anchor(named: "setup") == text.range(of: "<a name=\"setup\"></a>"))
        #expect(coordinator.scrollToAnchor(named: "setup", in: editor))
    }

    @Test func rawListsAndTablesHaveNativeMarkersAndGeometry() throws {
        let source = """
        <ol start="5"><li>First</li><li value="8">Second<ul><li>Nested</li></ul></li></ol>

        <table><thead><tr><th align="right">Size</th></tr></thead><tbody><tr><td><strong>42</strong></td></tr></tbody></table>
        """
        let (coordinator, editor) = makeEditor(source)
        let parsed = try #require(coordinator.parsedDocument(for: source).documentScans.scans.first as? HTMLScan)
        #expect(parsed.lists.first?.items.map(\.marker) == ["5.", "8.", "•"])
        #expect(parsed.lists.first?.items.map(\.depth) == [0, 0, 1])
        #expect(parsed.tables.first?.model.header == ["Size"])
        #expect(parsed.tables.first?.model.rows == [["**42**"]])
        #expect(parsed.tables.first?.model.alignments == [.right])

        let table = (source as NSString).range(of: "<table>")
        #expect(editor.textStorage?.attribute(.latexBounds, at: table.location, effectiveRange: nil) != nil)
        editor.setSelectedRange(NSRange(location: table.location + 1, length: 0))
        #expect(editor.textStorage?.attribute(.latexBounds, at: table.location, effectiveRange: nil) == nil)
        #expect(editor.string == source)
    }

    @Test func picturesUseTheMatchingAppearanceAndImageFallback() throws {
        let source = """
        <picture>
            <source media="(prefers-color-scheme: dark)" srcset="dark.png">
            <source media="(prefers-color-scheme: light)" srcset="light.png">
            <img src="docs/icon.png">
        </picture>
        <picture><source media="(prefers-color-scheme: dark)" srcset="dark.png"><img src="docs/icon.png"></picture>
        """
        let parsed = HTMLScan(source as NSString, tokens: MarkdownTokenizer.parseTokensViaAST(in: source), claimed: [])
        let first = try #require(parsed.images.first)
        let fallback = try #require(parsed.images.last)
        #expect(first.source(dark: true) == "dark.png")
        #expect(first.source(dark: false) == "light.png")
        #expect(fallback.source(dark: false) == "docs/icon.png")
        #expect((source as NSString).substring(with: first.range).hasPrefix("<picture>"))
    }

    @Test func imagesRefitWhenTheColumnWidthChanges() throws {
        let source = "Start\n\n<p align=\"center\"><img src=\"docs/icon.png\" width=\"400\"></p>\n\nEnd"
        let column = try makeColumn(source)
        let (editor, container) = (column.editor, column.container)
        let frame = container.frame
        let image = (source as NSString).range(of: "<p").location
        func width() -> CGFloat? {
            (editor.textStorage?.attribute(.latexBounds, at: image, effectiveRange: nil) as? NSValue)?.rectValue.width
        }
        #expect(width() == 400)

        container.setFrameSize(NSSize(width: 248, height: 450))
        editor.flushPendingTableWidthChangeUpdate()
        #expect(width() == 200)

        container.setFrameSize(frame.size)
        editor.flushPendingTableWidthChangeUpdate()
        #expect(width() == 400)
        #expect(editor.string == source)
    }

    @Test func aWideTableKeepsItsOverlayWhenTheColumnResizes() throws {
        let cells = (1...12).map { "<td>A fairly long cell \($0)</td>" }.joined()
        let source = "Start\n\n<table><tr>\(cells)</tr></table>\n\nEnd"
        let column = try makeColumn(source)
        let (editor, container) = (column.editor, column.container)
        let table = (source as NSString).range(of: "<table>").location
        #expect(editor.textStorage?.attribute(.scrollableBlockSourceID, at: table, effectiveRange: nil) is Int)
        #expect(editor.wideTableOverlays.count == 1)

        container.setFrameSize(NSSize(width: 248, height: 450))
        editor.flushPendingTableWidthChangeUpdate()
        #expect(editor.wideTableOverlays.count == 1)
    }

    @Test func whatATableHoldsIsNotStyledOnItsOwn() {
        let image = "<img src=\"docs/icon.png\" width=\"64\">"
        let source = """
        <table>
          <tr>
            <td>
              \(image)
            </td>
            <td>a<br>b<ul><li>c</li></ul><!-- note --></td>
          </tr>
        </table>

        \(image)
        """
        let text = source as NSString
        let scan = HTMLScan(text, tokens: MarkdownTokenizer.parseTokensViaAST(in: source), claimed: [])
        #expect(scan.tables.count == 1)
        #expect(scan.images.map(\.range) == [text.range(of: image, options: .backwards)])
        #expect(scan.breaks.isEmpty)
        #expect(scan.lists.isEmpty)
        #expect(scan.comments.isEmpty)

        // The cell's image line is table source, collapsed under the table.
        let (_, editor) = makeEditor(source)
        #expect(editor.textStorage?.attribute(.latexImage, at: text.range(of: image).location, effectiveRange: nil) == nil)
    }

    @Test func aBreakThatEndsItsLineAddsNoLine() {
        let source = "<b>Project</b><br>\nTagline<br>here\n\n<img src=\"docs/icon.png\" width=\"64\"><br>"
        let (coordinator, editor) = makeEditor(source)
        let text = source as NSString
        let ending = text.range(of: "<br>")
        let inside = text.range(of: "<br>here")
        #expect(editor.textStorage?.attribute(.displayReplacement, at: NSMaxRange(ending) - 1, effectiveRange: nil) == nil)
        #expect(editor.textStorage?.attribute(.foregroundColor, at: ending.location, effectiveRange: nil) as? NSColor == .clear)
        #expect(editor.textStorage?.attribute(.displayReplacement, at: inside.location + 3, effectiveRange: nil) as? String == "\u{2028}")

        // The break after the image belongs to it, so the image is still alone on its line.
        let image = text.range(of: "<img")
        let scan = coordinator.parsedDocument(for: source).documentScans.scans.first as? HTMLScan
        #expect(scan?.images.first?.range == NSRange(location: image.location, length: text.length - image.location))
        #expect(scan?.breaks.count == 2)
        #expect(editor.textStorage?.attribute(.latexIsBlock, at: image.location, effectiveRange: nil) as? Bool == true)
    }

    @Test func anImageTakesTheAlignmentOfTheParagraphAroundIt() {
        let source = """
        <p align="center">
        <a href="https://example.com"><img src="docs/icon.png" width="64"></a>
        Words
        </p>
        """
        let (_, editor) = makeEditor(source)
        let image = (source as NSString).range(of: "<a").location
        let paragraph = editor.textStorage?.attribute(.paragraphStyle, at: image, effectiveRange: nil) as? NSParagraphStyle
        #expect(editor.textStorage?.attribute(.latexIsBlock, at: image, effectiveRange: nil) as? Bool == true)
        #expect(paragraph?.alignment == .center)
    }

    @Test func aReadOnlyEditorShowsWhatDetailsHold() {
        let source = "<details>\n<summary>Setup</summary>\n\nBody\n\n</details>"
        let body = (source as NSString).range(of: "Body").location
        func bodyHeight(isEditable: Bool) -> CGFloat? {
            let (_, editor) = makeEditor(source, isEditable: isEditable)
            return (editor.textStorage?.attribute(.paragraphStyle, at: body, effectiveRange: nil) as? NSParagraphStyle)?.maximumLineHeight
        }
        // No caret can open it there, so it is open.
        #expect(bodyHeight(isEditable: true) == 0.1)
        #expect(bodyHeight(isEditable: false) != 0.1)
    }

    @Test func inlineElementsChangeTheFontTheyStandIn() {
        let source = "## Install <kbd>K</kbd>\n\n**bold <i>both</i>** <i>plain **strong** plain</i>"
        let (_, editor) = makeEditor(source, selection: source.utf16.count)
        let text = source as NSString
        func font(_ word: String) -> NSFont? {
            editor.textStorage?.attribute(.font, at: text.range(of: word).location, effectiveRange: nil) as? NSFont
        }
        func traits(_ word: String) -> NSFontTraitMask { font(word).map(NSFontManager.shared.traits(of:)) ?? [] }

        #expect(font("K</kbd>")?.pointSize == 14 * HeadingStyle.default.fontMultiplier(for: 2))
        #expect(traits("both").isSuperset(of: [.boldFontMask, .italicFontMask]))
        #expect(traits("strong").isSuperset(of: [.boldFontMask, .italicFontMask]))
        #expect(traits("plain").contains(.italicFontMask))
        #expect(!traits("plain").contains(.boldFontMask))
    }

    @Test func typingInsideACommentStaysIncremental() {
        func scans(_ source: String) -> DocumentScans {
            DocumentScans(source as NSString, tokens: MarkdownTokenizer.parseTokensViaAST(in: source), extensions: [HTMLExtension()])
        }
        let before = scans("<b>x</b> <!-- note --> end")
        #expect(scans("<b>x</b> <!-- notes --> end").matchesMarkers(of: before))
        // Closing it early leaves the rest outside it.
        #expect(!scans("<b>x</b> <!-- no --> te --> end").matchesMarkers(of: before))
        // Inside a tag, a letter can change what the tag pairs with.
        #expect(!scans("<i>x</b> <!-- note --> end").matchesMarkers(of: before))
    }

    @Test func aClickOnALinkReportsItsWholeElement() throws {
        let source = "<a href=\"guide.md\">see <b>the</b> guide</a>"
        let (coordinator, editor) = makeEditor(source, selection: source.utf16.count)
        var received: [MarkdownLinkActivation] = []
        coordinator.onLinkActivation = { received.append($0); return true }
        let click = (source as NSString).range(of: "the").location
        let link = try #require(editor.textStorage?.attribute(.link, at: click, effectiveRange: nil))

        #expect(coordinator.textView(editor, clickedOnLink: link, at: click))
        #expect(received.map(\.destination) == ["guide.md"])
        #expect(received.first?.sourceRange == NSRange(location: 0, length: source.utf16.count))
    }

    @Test func idsAndHeadingsAreAnchors() {
        let source = """
        <div id="top">
        Words
        </div>

        <p><img id="logo" src="docs/icon.png" width="64"></p>

        <h2 align="center">Usage</h2>

        ## Usage
        """
        let (coordinator, _) = makeEditor(source)
        let text = source as NSString
        let parsed = coordinator.parsedDocument(for: source)
        #expect(parsed.documentScans.anchor(named: "top") == text.range(of: "<div id=\"top\">\nWords\n</div>"))
        #expect(parsed.documentScans.anchor(named: "logo") == text.range(of: "<p><img id=\"logo\" src=\"docs/icon.png\" width=\"64\"></p>"))
        #expect(coordinator.heading(anchoredBy: "usage", in: parsed, text: text) == text.range(of: "<h2 align=\"center\">Usage</h2>"))
        #expect(coordinator.heading(anchoredBy: "usage-1", in: parsed, text: text) == text.range(of: "## Usage"))
    }

    @Test func laterExtensionsLeaveWhatHTMLClaimsAlone() {
        let source = "<!-- :smile: [^a] -->\n<code>:smile:</code>\n\nText[^a] :smile:\n\n[^a]: Note."
        let tokens = MarkdownTokenizer.parseTokensViaAST(in: source)
        let extensions: [any DocumentExtension] = [HTMLExtension(), FootnoteExtension(), EmojiExtension(aliases: ["smile": "😄"])]
        let scans = DocumentScans(source as NSString, tokens: tokens, extensions: extensions)
        let text = source as NSString
        let footnotes = scans.scans.compactMap { $0 as? FootnoteScan }.first?.footnotes.map(\.marker)
        let emoji = scans.scans.compactMap { $0 as? EmojiScan }.first?.emojis.map(\.range)
        #expect(footnotes == [text.range(of: "[^a]:"), text.range(of: "[^a]", options: [], range: NSRange(location: 30, length: text.length - 30))])
        #expect(emoji == [text.range(of: ":smile:", options: .backwards)])
    }

    /// An editor in a scroll view, whose column narrows and widens with its
    /// container. The views hold each other weakly, so a test keeps all four.
    private struct Column {
        let coordinator: NativeTextViewCoordinator
        let editor: NativeTextView
        let container: NativeTextViewContainer
        let scrollView: ClampedScrollView
    }

    private func makeColumn(_ source: String) throws -> Column {
        _ = NSApplication.shared
        let coordinator = NativeTextViewCoordinator(
            text: .constant(""), fontName: NSFont.systemFont(ofSize: 14).fontName, fontSize: 14,
            isWikiLinkActive: .constant(false), onLinkClick: nil, onInlineSelectionChange: nil
        )
        var configuration = MarkdownEditorConfiguration.default
        configuration.extensions = [HTMLExtension()]
        configuration.services.images = Images()
        coordinator.configuration = configuration

        let frame = NSRect(x: 0, y: 0, width: 600, height: 450)
        let editor = NativeTextView(frame: frame)
        let bridge = LayoutBridge(try #require(editor.textLayoutManager))
        editor.layoutBridge = bridge
        coordinator.layoutBridge = bridge
        editor.textContainer?.widthTracksTextView = true
        editor.textContainer?.lineFragmentPadding = 0
        editor.textContainerInset = NSSize(width: 24, height: 10)
        editor.configuration = configuration
        editor.delegate = coordinator
        coordinator.textView = editor
        let scrollView = ClampedScrollView(frame: frame)
        let container = NativeTextViewContainer(frame: frame)
        container.textView = editor
        container.addSubview(editor)
        scrollView.documentView = container
        coordinator.rebuildTextStorageAndStyle(editor, from: source)
        return Column(coordinator: coordinator, editor: editor, container: container, scrollView: scrollView)
    }

    private func makeEditor(_ source: String, selection: Int = 0, isEditable: Bool = true) -> (NativeTextViewCoordinator, NativeTextView) {
        _ = NSApplication.shared
        let coordinator = NativeTextViewCoordinator(
            text: .constant(""), fontName: NSFont.systemFont(ofSize: 14).fontName, fontSize: 14,
            isWikiLinkActive: .constant(false), onLinkClick: nil, onInlineSelectionChange: nil
        )
        var configuration = MarkdownEditorConfiguration.default
        configuration.extensions = [HTMLExtension()]
        configuration.services.images = Images()
        coordinator.configuration = configuration
        let editor = NativeTextView(frame: NSRect(x: 0, y: 0, width: 600, height: 400))
        editor.configuration = configuration
        editor.isEditable = isEditable
        editor.allowsUndo = true
        editor.delegate = coordinator
        coordinator.textView = editor
        coordinator.rebuildTextStorageAndStyle(editor, from: source, restoring: NSRange(location: selection, length: 0))
        return (coordinator, editor)
    }
}
