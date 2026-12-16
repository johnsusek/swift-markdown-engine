//
//  EmbedderInputHookTests.swift
//  MarkdownEngineTests
//
//  The embedder's first chance at key commands, paste and Find
//  (`onCommand`, `onPaste`, `findTarget`).
//

import AppKit
import Testing
@testable import MarkdownEngine

@MainActor
@Suite("Embedder input hooks")
struct EmbedderInputHookTests {
    private func makeCoordinator() -> NativeTextViewCoordinator {
        NativeTextViewCoordinator(
            text: .constant(""),
            fontName: "SF Pro Text",
            fontSize: 14,
            isWikiLinkActive: .constant(false),
            onLinkClick: nil,
            onInlineSelectionChange: nil
        )
    }

    @Test("A consumed command stops the engine's handling")
    func consumedCommand() {
        let textView = NativeTextView(frame: NSRect(x: 0, y: 0, width: 200, height: 100))
        var seen: [Selector] = []
        textView.onCommand = { selector in
            seen.append(selector)
            return selector == #selector(NSResponder.insertNewline(_:))
        }
        let coordinator = makeCoordinator()

        #expect(coordinator.textView(textView, doCommandBy: #selector(NSResponder.insertNewline(_:))))
        #expect(!coordinator.textView(textView, doCommandBy: #selector(NSResponder.moveDown(_:))))
        #expect(seen == [#selector(NSResponder.insertNewline(_:)), #selector(NSResponder.moveDown(_:))])
    }

    @Test("A consumed paste inserts nothing, from either paste command")
    func consumedPaste() {
        let textView = NativeTextView(frame: NSRect(x: 0, y: 0, width: 200, height: 100))
        textView.string = "draft"
        var pastes = 0
        textView.onPaste = { _ in
            pastes += 1
            return true
        }

        textView.paste(nil)
        textView.pasteAsPlainText(nil)

        #expect(pastes == 2)
        #expect(textView.string == "draft")
    }

    @Test("Find goes to the find target")
    func findTarget() {
        let textView = NativeTextView(frame: NSRect(x: 0, y: 0, width: 200, height: 100))
        let target = FindRecorder()
        textView.findTarget = target
        let item = NSMenuItem(title: "Find", action: #selector(NSResponder.performTextFinderAction(_:)), keyEquivalent: "f")
        item.tag = NSTextFinder.Action.showFindInterface.rawValue

        textView.performTextFinderAction(item)

        #expect(target.actions == [item.tag])
        #expect(textView.validateUserInterfaceItem(item) == target.enables)
    }
}

private final class FindRecorder: NSResponder, NSUserInterfaceValidations {
    var actions: [Int] = []
    let enables = true

    override func performTextFinderAction(_ sender: Any?) {
        actions.append((sender as? NSMenuItem)?.tag ?? -1)
    }

    func validateUserInterfaceItem(_ item: any NSValidatedUserInterfaceItem) -> Bool { enables }
}
