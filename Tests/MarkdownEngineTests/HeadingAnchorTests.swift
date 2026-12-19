//
//  HeadingAnchorTests.swift
//  MarkdownEngineTests
//
//  `[label](#anchor)` jumps to the heading with that GitHub anchor when the
//  host leaves the activation to the editor.
//

import AppKit
import SwiftUI
import Testing
@testable import MarkdownEngine

@MainActor
@Suite("Heading anchors")
struct HeadingAnchorTests {
    @Test func anchorsFollowGitHubSlugs() {
        _ = NSApplication.shared
        let source = "# Install\n\n## Getting *started*\n\n## Install\n\n### API &amp; [links](x.md)\n\nEnd"
        let text = source as NSString
        let coordinator = NativeTextViewCoordinator(
            text: .constant(source), fontName: NSFont.systemFont(ofSize: 14).fontName, fontSize: 14,
            isWikiLinkActive: .constant(false), onLinkClick: nil, onInlineSelectionChange: nil
        )
        let parsed = coordinator.parsedDocument(for: source)

        func line(_ marker: String) -> NSRange { text.range(of: marker) }

        #expect(coordinator.heading(anchoredBy: "install", in: parsed, text: text) == line("# Install"))
        #expect(coordinator.heading(anchoredBy: "install-1", in: parsed, text: text) == line("## Install"))
        #expect(coordinator.heading(anchoredBy: "Getting-Started", in: parsed, text: text) == line("## Getting *started*"))
        #expect(coordinator.heading(anchoredBy: "api--links", in: parsed, text: text) == line("### API &amp; [links](x.md)"))
        #expect(coordinator.heading(anchoredBy: "install-2", in: parsed, text: text) == nil)
    }

    @Test(arguments: ["usage", "missing"])
    func anUnconsumedFragmentStaysInTheDocument(fragment: String) async throws {
        _ = NSApplication.shared
        let source = "[Go](#\(fragment))\n\nText\n\n## Usage\n\nEnd"
        let wrapper = NativeTextViewWrapper(text: .constant(source), configuration: .default, isEditable: true)
        let coordinator = wrapper.makeCoordinator()
        coordinator.lastComputedStorage = source
        let textView = NativeTextView(frame: NSRect(x: 0, y: 0, width: 320, height: 120))
        textView.string = source
        textView.configuration = .default
        textView.isEditable = true
        textView.delegate = coordinator
        coordinator.textView = textView
        textView.setSelectedRange(NSRange(location: source.utf16.count, length: 0))

        // True keeps AppKit from opening the URL the link is styled with.
        let label = (source as NSString).range(of: "Go")
        #expect(coordinator.textView(textView, clickedOnLink: URL(string: "https://#\(fragment)")!, at: label.location))
        await withCheckedContinuation { (continuation: CheckedContinuation<Void, Never>) in
            DispatchQueue.main.async { continuation.resume() }
        }

        let heading = (source as NSString).range(of: "## Usage")
        let expected = fragment == "usage" ? NSMaxRange(heading) : source.utf16.count
        #expect(textView.selectedRange() == NSRange(location: expected, length: 0))
    }

    @Test(arguments: [false, true])
    func anUnconsumedFragmentScrollsToItsHeading(hostConsumes: Bool) async throws {
        _ = NSApplication.shared
        let source = "[Go](#usage)\n\nText\n\n## Usage\n\nEnd"
        var received: [MarkdownLinkActivation] = []
        let wrapper = NativeTextViewWrapper(
            text: .constant(source),
            configuration: .default,
            isEditable: true,
            onLinkActivation: { received.append($0); return hostConsumes }
        )
        let coordinator = wrapper.makeCoordinator()
        coordinator.lastComputedStorage = source
        let textView = NativeTextView(frame: NSRect(x: 0, y: 0, width: 320, height: 120))
        textView.string = source
        textView.configuration = .default
        textView.isEditable = true
        textView.delegate = coordinator
        coordinator.textView = textView
        textView.setSelectedRange(NSRange(location: source.utf16.count, length: 0))

        let label = (source as NSString).range(of: "Go")
        #expect(coordinator.textView(textView, clickedOnLink: URL(string: "https://#usage")!, at: label.location))
        await withCheckedContinuation { (continuation: CheckedContinuation<Void, Never>) in
            DispatchQueue.main.async { continuation.resume() }
        }

        #expect(received.map(\.destination) == ["#usage"])
        let heading = (source as NSString).range(of: "## Usage")
        let expected = hostConsumes ? source.utf16.count : NSMaxRange(heading)
        #expect(textView.selectedRange() == NSRange(location: expected, length: 0))
    }

    @Test func aHostRevealsAnAnchor() async {
        _ = NSApplication.shared
        let source = "Text\n\n## Usage\n\nEnd"
        let wrapper = NativeTextViewWrapper(text: .constant(source), configuration: .default)
        let coordinator = wrapper.makeCoordinator()
        coordinator.lastComputedStorage = source
        let textView = NativeTextView(frame: NSRect(x: 0, y: 0, width: 320, height: 120))
        textView.string = source
        textView.delegate = coordinator
        coordinator.textView = textView

        #expect(textView.revealMarkdownAnchor("usage"))
        #expect(!textView.revealMarkdownAnchor("missing"))
        #expect(!NSTextView().revealMarkdownAnchor("usage"))
        await withCheckedContinuation { (continuation: CheckedContinuation<Void, Never>) in
            DispatchQueue.main.async { continuation.resume() }
        }

        let heading = (source as NSString).range(of: "## Usage")
        #expect(textView.selectedRange() == NSRange(location: NSMaxRange(heading), length: 0))
    }
}
