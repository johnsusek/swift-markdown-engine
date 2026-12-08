//
//  AlertExtensionTests.swift
//  MarkdownEngineTests
//
//  `> [!NOTE]` and its four siblings show a title over the marker and color
//  the blockquote's bar; the source stays as written.
//

import AppKit
import SwiftUI
import Testing
@testable import MarkdownEngine

@MainActor
@Suite("Alert extension")
struct AlertExtensionTests {
    @Test func allFiveAlertsShowTitlesAndKeepTheirSource() throws {
        let kinds = ["NOTE", "TIP", "IMPORTANT", "WARNING", "CAUTION"]
        let source = kinds.map { "> [!\($0)]\n> Body" }.joined(separator: "\n\n")
        let (coordinator, editor) = makeEditor(source, extensions: [AlertExtension()])
        let scan = try #require(coordinator.parsedDocument(for: source).documentScans.scans.first as? AlertScan)
        #expect(scan.alerts.map(\.kind.rawValue) == kinds.map { $0.lowercased() })

        let content = try #require(editor.textLayoutManager?.textContentManager as? NSTextContentStorage)
        let first = try #require(scan.alerts.first)
        let line = (source as NSString).lineRange(for: first.marker)
        let shown = try #require(editor.textContentStorage(content, textParagraphWith: line))
        #expect(shown.attributedString.string.contains("Note"))
        #expect(shown.attributedString.length == line.length)
        #expect(editor.textStorage?.attribute(.blockquoteAccent, at: first.range.location, effectiveRange: nil) as? NSColor == .systemBlue)

        editor.setSelectedRange(NSRange(location: first.marker.location + 1, length: 0))
        #expect(editor.textContentStorage(content, textParagraphWith: line) == nil)
        #expect(editor.string == source)
    }

    @Test func colorsCanBeReplaced() {
        let source = "> [!WARNING]\n> Careful"
        let (_, editor) = makeEditor(source, extensions: [AlertExtension(colors: [.warning: .systemPink])])
        #expect(editor.textStorage?.attribute(.blockquoteAccent, at: 0, effectiveRange: nil) as? NSColor == .systemPink)
    }

    @Test func onlyAQuotesFirstLineMakesAnAlert() {
        let source = """
        > Regular quote
        > [!NOTE]

        ```markdown
        > [!TIP]
        ```

        > [!CAUTION] with words after
        """
        let scan = AlertScan(source as NSString, tokens: MarkdownTokenizer.parseTokensViaAST(in: source), claimed: [])
        #expect(scan.alerts.isEmpty)
    }

    @Test func aQuoteThatGainsOrLosesALineIsANewStructure() {
        func scans(_ source: String) -> DocumentScans {
            DocumentScans(source as NSString, tokens: MarkdownTokenizer.parseTokensViaAST(in: source), extensions: [AlertExtension()])
        }
        let alert = scans("> [!NOTE]\n> one\n> two\n> three\n\nEnd")
        // Typing in the body moves nothing.
        #expect(scans("> [!NOTE]\n> one more\n> two\n> three\n\nEnd").matchesMarkers(of: alert))
        // A middle line that loses its `>` ends the alert there.
        #expect(!scans("> [!NOTE]\n> one\n two\n> three\n\nEnd").matchesMarkers(of: alert))
        // A quote that joins the alert from below makes it longer.
        #expect(!scans("> [!NOTE]\n> one\n> two").matchesMarkers(of: scans("> [!NOTE]\n> one\n\n> two")))
    }

    @Test func aNewPaletteIsANewRegistry() {
        let registry = ExtensionRegistry(extensions: [AlertExtension()])
        #expect(registry.fingerprint == ExtensionRegistry(extensions: [AlertExtension()]).fingerprint)
        #expect(registry.fingerprint != ExtensionRegistry(extensions: [AlertExtension(colors: [.note: .systemPink])]).fingerprint)
    }

    private func makeEditor(_ source: String, extensions: [any MarkdownExtension]) -> (NativeTextViewCoordinator, NativeTextView) {
        _ = NSApplication.shared
        let coordinator = NativeTextViewCoordinator(
            text: .constant(""), fontName: NSFont.systemFont(ofSize: 14).fontName, fontSize: 14,
            isWikiLinkActive: .constant(false), onLinkClick: nil, onInlineSelectionChange: nil
        )
        var configuration = MarkdownEditorConfiguration.default
        configuration.extensions = extensions
        coordinator.configuration = configuration
        let editor = NativeTextView(frame: NSRect(x: 0, y: 0, width: 600, height: 400))
        editor.configuration = configuration
        editor.isEditable = true
        editor.delegate = coordinator
        coordinator.textView = editor
        coordinator.rebuildTextStorageAndStyle(editor, from: source)
        return (coordinator, editor)
    }
}
