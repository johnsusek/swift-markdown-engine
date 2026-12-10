//
//  ExternalEditUndoTests.swift
//  MarkdownEngineTests
//
//  `externalEditUndoName`: a change to the text from outside the editor lands
//  as one undoable edit over the span that differs. Headless.
//

import AppKit
import SwiftUI
import Testing
@testable import MarkdownEngine

@MainActor
@Suite("External edits are undoable")
struct ExternalEditUndoTests {

    private func makeEditor(_ text: String, raw: Bool = false) -> (NativeTextViewCoordinator, NativeTextView) {
        _ = NSApplication.shared
        let coordinator = NativeTextViewCoordinator(
            text: .constant(""), fontName: "SF Pro Text", fontSize: 14,
            isWikiLinkActive: .constant(false), onLinkClick: nil, onInlineSelectionChange: nil
        )
        coordinator.documentId = "A"
        coordinator.configuration.rawSourceMode = raw
        let textView = NativeTextView(frame: NSRect(x: 0, y: 0, width: 600, height: 400))
        textView.isEditable = true
        textView.allowsUndo = true
        textView.configuration = coordinator.configuration
        textView.delegate = coordinator
        coordinator.textView = textView
        coordinator.rebuildTextStorageAndStyle(textView, from: text)
        return (coordinator, textView)
    }

    @Test("The change is one undo step that brings the old text back", arguments: [false, true])
    func undoRestoresPreviousText(raw: Bool) {
        let (coordinator, textView) = makeEditor("# Title\n\nOne\nTwo\nThree\n", raw: raw)
        let changed = "# Title\n\nOne\n2\nThree\nFour\n"

        #expect(coordinator.applyExternalEdit(changed, named: "Change on Disk", to: textView))
        #expect(textView.string == changed)
        #expect(coordinator.lastSyncedText == changed)
        #expect(textView.undoManager?.undoActionName == "Change on Disk")

        textView.undoManager?.undo()
        #expect(textView.string == "# Title\n\nOne\nTwo\nThree\n")
        textView.undoManager?.redo()
        #expect(textView.string == changed)
    }

    @Test("Only the differing span is replaced; a caret before it stays")
    func caretBeforeChangeStays() {
        let (coordinator, textView) = makeEditor("alpha beta gamma\n")
        textView.setSelectedRange(NSRange(location: 2, length: 0))

        #expect(coordinator.applyExternalEdit("alpha beta delta\n", named: "Change on Disk", to: textView))
        #expect(textView.selectedRange() == NSRange(location: 2, length: 0))
    }

    @Test("Canonically equivalent text still replaces the bytes")
    func comparesByScalar() {
        let (coordinator, textView) = makeEditor("caf\u{E9}\n")

        #expect(coordinator.applyExternalEdit("cafe\u{301}\n", named: "Change on Disk", to: textView))
        #expect(Array(textView.string.unicodeScalars) == Array("cafe\u{301}\n".unicodeScalars))
    }

    @Test("A wiki link with an id is left to a rebuild")
    func wikiLinkIdDeclines() {
        let (coordinator, textView) = makeEditor("See notes.\n")

        #expect(!coordinator.applyExternalEdit("See [[Notes|1234]].\n", named: "Change on Disk", to: textView))
        #expect(textView.string == "See notes.\n")
    }

    @Test("Identical text registers nothing")
    func identicalTextIsNoOp() {
        let (coordinator, textView) = makeEditor("Same\n")

        #expect(coordinator.applyExternalEdit("Same\n", named: "Change on Disk", to: textView))
        #expect(textView.undoManager?.canUndo != true)
    }
}
