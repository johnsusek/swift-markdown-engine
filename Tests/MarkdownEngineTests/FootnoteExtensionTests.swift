//
//  FootnoteExtensionTests.swift
//  MarkdownEngineTests
//
//  Footnotes number by first reference, show their numbers through the
//  layout only, and jump between reference and definition.
//

import AppKit
import SwiftUI
import Testing
@testable import MarkdownEngine

@MainActor
@Suite("Footnote extension")
struct FootnoteExtensionTests {
    private let source = """
    A[^second], B[^first], C[^second], and [^unknown].

    [^first]: First definition.
    [^second]: Second definition.
    """

    @Test func referencesNumberInOrderAndAnchorBothWays() throws {
        let (coordinator, editor) = makeEditor(source)
        let text = source as NSString
        let scans = coordinator.parsedDocument(for: source).documentScans
        let scan = try #require(scans.scans.first as? FootnoteScan)
        let reference = text.range(of: "[^second]")
        let definition = text.range(of: "[^second]:")

        #expect(scan.footnotes.filter { !$0.isDefinition }.map(\.number) == [1, 2, 1])
        #expect(scans.anchor(named: "fn-1") == definition)
        #expect(scans.anchor(named: "fnref-1") == reference)
        #expect(editor.textStorage?.attribute(.linkDestination, at: reference.location, effectiveRange: nil) as? String == "#fn-1")
        #expect(editor.textStorage?.attribute(.linkDestination, at: definition.location, effectiveRange: nil) as? String == "#fnref-1")
        #expect(editor.textStorage?.attribute(.displayReplacement, at: text.range(of: "[^unknown]").location, effectiveRange: nil) == nil)

        editor.setSelectedRange(NSRange(location: reference.location + 1, length: 0))
        #expect(editor.textStorage?.attribute(.linkDestination, at: reference.location, effectiveRange: nil) == nil)
        #expect(coordinator.lastComputedStorage == source)
    }

    @Test(arguments: [false, true])
    func aClickJumpsToTheDefinitionUnlessTheHostTakesIt(hostConsumes: Bool) async throws {
        let (coordinator, editor) = makeEditor(source)
        let text = source as NSString
        var received: [MarkdownLinkActivation] = []
        coordinator.onLinkActivation = { received.append($0); return hostConsumes }
        let reference = text.range(of: "[^second]")
        // On the shown digit, where a Markdown link's edge would open its source instead.
        let click = reference.location
        let link = try #require(editor.textStorage?.attribute(.link, at: click, effectiveRange: nil))

        #expect(coordinator.textView(editor, clickedOnLink: link, at: click))
        await withCheckedContinuation { (continuation: CheckedContinuation<Void, Never>) in
            DispatchQueue.main.async { continuation.resume() }
        }

        #expect(received.map(\.destination) == ["#fn-1"])
        #expect(received.first?.sourceRange == reference)
        let definitionEnd = NSMaxRange(text.range(of: "[^second]:"))
        #expect((editor.selectedRange().location == definitionEnd) != hostConsumes)
    }

    @Test func aClickReportsTheWholeMarkerWhereverItsAttributeRunsEnd() throws {
        let (coordinator, editor) = makeEditor(source)
        let reference = (source as NSString).range(of: "[^second]")
        var received: [MarkdownLinkActivation] = []
        coordinator.onLinkActivation = { received.append($0); return true }
        // Another attribute over part of the marker splits its run in two.
        editor.textStorage?.addAttribute(.backgroundColor, value: NSColor.red, range: NSRange(location: reference.location, length: 2))
        let link = try #require(editor.textStorage?.attribute(.link, at: reference.location, effectiveRange: nil))

        #expect(coordinator.textView(editor, clickedOnLink: link, at: reference.location))
        #expect(received.first?.sourceRange == reference)
    }

    @Test func codeKeepsItsBrackets() {
        let fenced = "Note[^a].\n\n```\n[^a]\n```\n\n[^a]: Text."
        let scan = FootnoteScan(fenced as NSString, tokens: MarkdownTokenizer.parseTokensViaAST(in: fenced), claimed: [])
        #expect(scan.footnotes.map(\.marker) == [(fenced as NSString).range(of: "[^a]:"), (fenced as NSString).range(of: "[^a]")])
    }

    private func makeEditor(_ source: String) -> (NativeTextViewCoordinator, NativeTextView) {
        _ = NSApplication.shared
        let coordinator = NativeTextViewCoordinator(
            text: .constant(""), fontName: NSFont.systemFont(ofSize: 14).fontName, fontSize: 14,
            isWikiLinkActive: .constant(false), onLinkClick: nil, onInlineSelectionChange: nil
        )
        var configuration = MarkdownEditorConfiguration.default
        configuration.extensions = [FootnoteExtension()]
        coordinator.configuration = configuration
        coordinator.lastComputedStorage = source
        let editor = NativeTextView(frame: NSRect(x: 0, y: 0, width: 600, height: 400))
        editor.configuration = configuration
        editor.isEditable = true
        editor.delegate = coordinator
        coordinator.textView = editor
        coordinator.rebuildTextStorageAndStyle(editor, from: source, restoring: NSRange(location: source.utf16.count, length: 0))
        return (coordinator, editor)
    }
}
