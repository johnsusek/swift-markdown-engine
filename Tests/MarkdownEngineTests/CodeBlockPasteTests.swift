//
//  CodeBlockPasteTests.swift
//  MarkdownEngineTests
//
//  A paste inside a code block goes in as copied, minus its own outer fences.
//

import AppKit
import Testing
@testable import MarkdownEngine

@MainActor
@Suite("Code block paste", .serialized)
struct CodeBlockPasteTests {
    private func pasted(_ clip: String, at location: Int, length: Int = 0, into document: String) -> String {
        _ = NSApplication.shared
        let pasteboard = NSPasteboard.general
        let saved = pasteboard.string(forType: .string)
        defer {
            pasteboard.clearContents()
            if let saved { pasteboard.setString(saved, forType: .string) }
        }
        pasteboard.clearContents()
        pasteboard.setString(clip, forType: .string)

        let coordinator = NativeTextViewCoordinator(
            text: .constant(""), fontName: "SF Pro Text", fontSize: 14,
            isWikiLinkActive: .constant(false), onLinkClick: nil, onInlineSelectionChange: nil
        )
        let textView = NativeTextView(frame: NSRect(x: 0, y: 0, width: 400, height: 200))
        textView.delegate = coordinator
        textView.string = document
        textView.setSelectedRange(NSRange(location: location, length: length))
        textView.paste(nil)
        return textView.string
    }

    @Test("inside a fence: no bullet rewrite, blank lines kept, outer fences dropped")
    func insideFence() {
        let document = "```\nlet a = 1\n\n```"
        #expect(pasted("```\n• x\n\n\n\ny\n```", at: 14, into: document) == "```\nlet a = 1\n• x\n\n\n\ny\n```")
    }

    @Test("at the closing fence the fence stays on its own line")
    func atClosingFence() {
        #expect(pasted("x", at: 4, into: "```\n```") == "```\nx\n```")
        #expect(pasted("x", at: 14, into: "```\nlet a = 1\n```") == "```\nlet a = 1\nx\n```")
    }

    @Test("CRLF goes in as LF")
    func crlf() {
        #expect(pasted("a\r\nb", at: 4, into: "```\n\n```") == "```\na\nb\n```")
        #expect(pasted("- a\r\n- b", at: 2, into: "* ") == "* a\n* b")
    }

    @Test("replacing an item's text counts as an empty item")
    func selectionOnItem() {
        #expect(pasted("- a", at: 2, length: 3, into: "- foo") == "- a")
    }

    @Test("outside a fence the paste is still cleaned up")
    func outsideFence() {
        #expect(pasted("• x", at: 0, into: "") == "- x")
    }
}
