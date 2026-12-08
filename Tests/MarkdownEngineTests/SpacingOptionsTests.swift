//
//  SpacingOptionsTests.swift
//  MarkdownEngineTests
//
//  `HeadingStyle.bottomSpacing`, `ParagraphStyle.blankLineHeight` and
//  `TableStyle` change only the spacing they name, and leave the default
//  layout alone when unset.
//

import AppKit
import SwiftUI
import Testing
@testable import MarkdownEngine

@MainActor
struct SpacingOptionsTests {
    private let fontName = NSFont.systemFont(ofSize: 14).fontName

    private func paragraphStyles(_ source: String, configuration: MarkdownEditorConfiguration, at marker: String, offset: Int = 0) -> [NSParagraphStyle] {
        let location = (source as NSString).range(of: marker).location + offset
        return MarkdownASTStyler.styleAttributes(text: source, fontName: fontName, fontSize: 14, configuration: configuration)
            .filter { NSLocationInRange(location, $0.range) }
            .compactMap { $0.attributes[.paragraphStyle] as? NSParagraphStyle }
    }

    @Test func headingBottomSpacingReplacesTheBodySpacing() {
        _ = NSApplication.shared
        let source = "# Title\n\nBody"
        var configuration = MarkdownEditorConfiguration.default
        let standard = paragraphStyles(source, configuration: configuration, at: "Title").last?.paragraphSpacing
        configuration.headings.bottomSpacing = 3

        #expect(paragraphStyles(source, configuration: configuration, at: "Title").last?.paragraphSpacing == 3)
        #expect(standard != 3)
    }

    @Test func blankLinesTakeTheirOwnHeight() {
        _ = NSApplication.shared
        let source = "First\n\nSecond"
        var configuration = MarkdownEditorConfiguration.default
        #expect(paragraphStyles(source, configuration: configuration, at: "\n\n", offset: 1).isEmpty)

        configuration.paragraph.blankLineHeight = 4
        let blank = paragraphStyles(source, configuration: configuration, at: "\n\n", offset: 1).last
        #expect(blank?.minimumLineHeight == 4)
        #expect(blank?.maximumLineHeight == 4)
        #expect(paragraphStyles(source, configuration: configuration, at: "Second").allSatisfy { $0.maximumLineHeight != 4 })
    }

    @Test func cellInsetsSizeTheTableAndKeyItsImage() throws {
        _ = NSApplication.shared
        let source = "| a | b |\n|---|---|\n| 1 | 2 |"
        let parsed = try #require(MarkdownStyler.parseTableSource(source))
        let aqua = try #require(NSAppearance(named: .aqua))

        func image(_ insets: TextInsets) -> (image: NSImage, rendered: Bool) {
            var configuration = MarkdownEditorConfiguration.default
            configuration.table.cellInsets = insets
            let font = NSFont.systemFont(ofSize: 15)
            let ctx = MarkdownStyler.StylingContext(
                nsText: source as NSString, tokens: [], codeTokens: [], activeTokenIndices: [],
                baseFont: font, layoutBridge: nil, baseDefaultLineHeight: 18,
                codeBackgroundColor: .windowBackgroundColor, latexMarkerFont: font,
                configuration: configuration, wikiLinkIDProvider: { _ in nil }
            )
            return MarkdownStyler.tableImage(for: source, parsed: parsed, ctx: ctx, appearance: aqua, availableWidth: 2000)
        }

        let standard = image(TableStyle.default.cellInsets)
        let roomy = image(TextInsets(horizontal: 22, vertical: 16))

        #expect(roomy.rendered)
        #expect(roomy.image.size.width >= standard.image.size.width + 2 * 20 - 0.5)
        #expect(roomy.image.size.height >= standard.image.size.height + 2 * 2 * 10 - 0.5)
    }

    @Test func tableTopSpacingSetsTheSpaceAbove() throws {
        _ = NSApplication.shared
        let source = "Intro\n\n| a | b |\n|---|---|\n| 1 | 2 |\n\nEnd"
        let table = (source as NSString).range(of: "| a").location

        func spacingAbove(_ configuration: MarkdownEditorConfiguration) throws -> CGFloat? {
            let coordinator = NativeTextViewCoordinator(
                text: .constant(""), fontName: fontName, fontSize: 14,
                isWikiLinkActive: .constant(false), onLinkClick: nil, onInlineSelectionChange: nil
            )
            coordinator.configuration = configuration
            let editor = NativeTextView(frame: NSRect(x: 0, y: 0, width: 600, height: 400))
            let layout = try #require(editor.textLayoutManager)
            coordinator.layoutBridge = LayoutBridge(layout)
            editor.configuration = configuration
            editor.delegate = coordinator
            coordinator.textView = editor
            coordinator.rebuildTextStorageAndStyle(editor, from: source, restoring: NSRange(location: source.utf16.count, length: 0))
            return (editor.textStorage?.attribute(.paragraphStyle, at: table, effectiveRange: nil) as? NSParagraphStyle)?.paragraphSpacingBefore
        }

        var configuration = MarkdownEditorConfiguration.default
        #expect(try spacingAbove(configuration) != 20)

        configuration.table.topSpacing = 20
        #expect(try spacingAbove(configuration) == 20)
    }
}
