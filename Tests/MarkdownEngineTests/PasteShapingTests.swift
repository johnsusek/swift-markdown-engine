//
//  PasteShapingTests.swift
//  MarkdownEngineTests
//
//  Pastes onto list items, quotes and code blocks keep one marker, stay in
//  the list or quote they land in, and go into code as copied.
//

import Foundation
import Testing
@testable import MarkdownEngine

@Suite("Paste shaping")
struct PasteShapingTests {

    private func paste(_ text: String, at location: Int, into document: String) -> String {
        MarkdownLists.shapedPaste(text, at: location, in: document)
    }

    // MARK: Empty list items

    @Test("dash and star bullets are dropped on an empty item")
    func bulletOnEmptyItem() {
        #expect(paste("- item", at: 2, into: "- ") == "item")
        #expect(paste("* item", at: 2, into: "* ") == "item")
    }

    @Test("numbered and task markers are dropped on an empty item")
    func numberedAndTask() {
        #expect(paste("1. a", at: 3, into: "1. ") == "a")
        #expect(paste("- [ ] task", at: 6, into: "- [ ] ") == "task")
        #expect(paste("- a", at: 3, into: "1. ") == "a")
    }

    @Test("item with text keeps the pasted marker")
    func itemWithText() {
        #expect(paste("- a", at: 5, into: "- foo") == "- a")
    }

    @Test("caret before the line's end keeps the pasted marker")
    func caretMidMarker() {
        #expect(paste("- a", at: 1, into: "- ") == "- a")
    }

    @Test("plain line and unbulleted paste are unchanged")
    func unchanged() {
        #expect(paste("- a", at: 0, into: "") == "- a")
        #expect(paste("item", at: 2, into: "- ") == "item")
        #expect(paste("a\nb", at: 2, into: "  - ") == "a\nb")
    }

    // MARK: Nesting and bullet style

    @Test("lines after the first take the item's indentation")
    func indentation() {
        #expect(paste("- a\n- b\n  - c", at: 4, into: "  - ") == "a\n  - b\n    - c")
    }

    @Test("indented item after other lines")
    func indentedItemMidDocument() {
        #expect(paste("- two\n- three", at: 10, into: "- one\n  - \n- four") == "two\n  - three")
    }

    @Test("pasted bullets take the item's bullet character")
    func bulletStyle() {
        #expect(paste("- a\n- b\n  + c", at: 2, into: "* ") == "a\n* b\n  * c")
    }

    @Test("numbered item leaves pasted bullets alone")
    func numberedKeepsBullets() {
        #expect(paste("- a\n- b", at: 3, into: "1. ") == "a\n- b")
    }

    @Test("fenced code and thematic breaks in the paste keep their dashes")
    func fencesAndBreaks() {
        #expect(paste("- a\n```\n- x\n```\n* * *", at: 2, into: "+ ") == "a\n```\n- x\n```\n* * *")
    }

    @Test("blank lines stay blank")
    func blankLines() {
        #expect(paste("- a\n\n- b", at: 4, into: "  - ") == "a\n\n  - b")
    }

    // MARK: Quotes

    @Test("quoted paste onto an empty quote line keeps one level")
    func quoteOnEmptyQuote() {
        #expect(paste("> a", at: 2, into: "> ") == "a")
        #expect(paste("> a\n> b", at: 2, into: "> ") == "a\n> b")
    }

    @Test("nested pasted quotes stay nested by one level")
    func nestedPastedQuote() {
        #expect(paste("> a\n>> b", at: 2, into: "> ") == "a\n> > b")
    }

    @Test("quote line with text keeps the first line's marker")
    func quoteWithText() {
        #expect(paste("> a\n> b", at: 5, into: "> foo") == "> a\n> b")
    }

    @Test("unquoted multi-line paste still gets the prefix")
    func unquotedPaste() {
        #expect(paste("a\nb", at: 2, into: "> ") == "a\n> b")
    }

    // MARK: Code blocks

    @Test("a whole fenced block loses its outer fences")
    func codeFences() {
        #expect(MarkdownLists.codePaste("```swift\nlet a = 1\n\n\nlet b = 2\n```\n") == "let a = 1\n\n\nlet b = 2")
        #expect(MarkdownLists.codePaste("~~~\nx\n~~~") == "x")
    }

    @Test("code without fences is unchanged")
    func codeWithoutFences() {
        #expect(MarkdownLists.codePaste("  - a\n\n\n\nb\n") == "  - a\n\n\n\nb\n")
        #expect(MarkdownLists.codePaste("```") == "```")
    }

    @Test("several fenced blocks keep their fences")
    func severalCodeBlocks() {
        let clip = "```\na\n```\ntext\n```\nb\n```"
        #expect(MarkdownLists.codePaste(clip) == clip)
        #expect(MarkdownLists.codePaste("```\na\n``` not a close") == "```\na\n``` not a close")
    }
}
