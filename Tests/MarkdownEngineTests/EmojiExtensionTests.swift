//
//  EmojiExtensionTests.swift
//  MarkdownEngineTests
//
//  `:name:` shortcodes show their emoji through the layout only: the storage
//  keeps the shortcode, and the caret inside one shows it again.
//

import AppKit
import SwiftUI
import Testing
@testable import MarkdownEngine

@MainActor
@Suite("Emoji extension")
struct EmojiExtensionTests {
    private struct Images: EmbeddedImageProvider {
        func image(for reference: EmbeddedImageRequest) -> NSImage? {
            reference.name == "https://example.com/shipit.png" ? NSImage(size: NSSize(width: 20, height: 20)) : nil
        }

        func fingerprint() -> AnyHashable { 0 }
    }

    private let emoji = EmojiExtension(aliases: ["+1": "👍", "shipit": "https://example.com/shipit.png", "smile": "😄"])

    @Test func shortcodesShowTheirEmojiAndKeepTheirSource() throws {
        let source = "Good :+1: :shipit: :unknown_alias: [:+1:](https://example.com)"
        let (coordinator, editor) = makeEditor(source)
        let text = source as NSString
        let native = text.range(of: ":+1:")
        let linked = text.range(of: ":+1:", options: .backwards)
        let image = text.range(of: ":shipit:")
        let content = try #require(editor.textLayoutManager?.textContentManager as? NSTextContentStorage)
        let paragraph = try #require(editor.textContentStorage(content, textParagraphWith: NSRange(location: 0, length: text.length)))

        #expect(paragraph.attributedString.string.contains("👍"))
        #expect(paragraph.attributedString.length == text.length)
        #expect(editor.textStorage?.attribute(.displayReplacement, at: linked.location, effectiveRange: nil) is String)
        #expect(editor.textStorage?.attribute(.latexImage, at: image.location, effectiveRange: nil) is NSImage)
        let scan = try #require(coordinator.parsedDocument(for: source).documentScans.scans.first as? EmojiScan)
        #expect(scan.emojis.map { text.substring(with: $0.range) } == [":+1:", ":shipit:", ":+1:"])

        editor.setSelectedRange(NSRange(location: native.location + 1, length: 0))
        #expect(editor.textStorage?.attribute(.displayReplacement, at: native.location, effectiveRange: nil) == nil)
        #expect(editor.string == source)
    }

    @Test func codeEscapesAndURLsKeepTheirShortcodes() {
        let source = """
        `:smile:` \\:smile: https://example.com/:smile:

        ```
        :smile:
        ```
        """
        let (_, editor) = makeEditor(source)
        let text = source as NSString
        var location = 0
        while true {
            let found = text.range(of: ":smile:", range: NSRange(location: location, length: text.length - location))
            guard found.location != NSNotFound else { break }
            #expect(editor.textStorage?.attribute(.displayReplacement, at: found.location, effectiveRange: nil) == nil)
            location = NSMaxRange(found)
        }
    }

    @Test func aTableKeepsItsShortcodes() {
        let source = "| Name | Mark |\n| --- | --- |\n| a | :smile: |\n\n:smile:"
        let tokens = MarkdownTokenizer.parseTokensViaAST(in: source)
        let scan = EmojiScan(source as NSString, tokens: tokens, claimed: [], aliases: emoji.aliases)
        #expect(scan.emojis.map(\.range) == [(source as NSString).range(of: ":smile:", options: .backwards)])
    }

    @Test func aNewAliasTableIsANewRegistry() {
        let registry = ExtensionRegistry(extensions: [EmojiExtension(aliases: ["smile": "😄"])])
        let same = ExtensionRegistry(extensions: [EmojiExtension(aliases: ["smile": "😄"])])
        let other = ExtensionRegistry(extensions: [EmojiExtension(aliases: ["smile": "🙂"])])
        #expect(registry.fingerprint == same.fingerprint)
        #expect(registry.fingerprint != other.fingerprint)
    }

    @Test func editsThatLeaveTheMarkersAloneStayIncremental() {
        func scans(_ source: String) -> DocumentScans {
            DocumentScans(source as NSString, tokens: MarkdownTokenizer.parseTokensViaAST(in: source), extensions: [emoji])
        }
        let before = scans("- one :smile:\n- two\n\nEnd :+1:")

        // Return in a list and the new item's marker: an edit nobody tracked.
        #expect(scans("- one :smile:\n- two\n- \n\nEnd :+1:").matchesMarkers(of: before))
        // Typing inside a shortcode changes that emoji and nothing else.
        #expect(scans("- one :shipit:\n- two\n\nEnd :+1:").matchesMarkers(of: before))
        // A shortcode that stops being one is a new structure.
        #expect(!scans("- one smile:\n- two\n\nEnd :+1:").matchesMarkers(of: before))
        #expect(!scans("- one :smile:\n- two :smile:\n\nEnd :+1:").matchesMarkers(of: before))
    }

    @Test func noExtensionLeavesTheContentStorageAlone() throws {
        let editor = NativeTextView(frame: NSRect(x: 0, y: 0, width: 600, height: 400))
        let content = try #require(editor.textLayoutManager?.textContentManager as? NSTextContentStorage)
        var configuration = MarkdownEditorConfiguration.default
        configuration.extensions = [emoji]
        editor.configuration = configuration
        #expect(content.delegate === editor)

        editor.configuration = .default
        #expect(content.delegate == nil)
    }

    private func makeEditor(_ source: String) -> (NativeTextViewCoordinator, NativeTextView) {
        _ = NSApplication.shared
        let coordinator = NativeTextViewCoordinator(
            text: .constant(""), fontName: NSFont.systemFont(ofSize: 14).fontName, fontSize: 14,
            isWikiLinkActive: .constant(false), onLinkClick: nil, onInlineSelectionChange: nil
        )
        var configuration = MarkdownEditorConfiguration.default
        configuration.extensions = [emoji]
        configuration.services.images = Images()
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
