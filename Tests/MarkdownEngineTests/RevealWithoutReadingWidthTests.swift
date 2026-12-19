//
//  RevealWithoutReadingWidthTests.swift
//  MarkdownEngineTests
//
//  Without a reading column the text view still sits in a container inside
//  the scroll view, so AppKit's own scrollRangeToVisible leaves the document
//  where it is. Find's next match and in-document anchors rely on it.
//

import AppKit
import SwiftUI
import Testing
@testable import MarkdownEngine

@MainActor
@Suite("Reveal without a reading column", .serialized)
struct RevealWithoutReadingWidthTests {

    private static let document = (1...200).map { "Paragraph \($0) of the document." }.joined(separator: "\n\n")

    private static func findTextView(_ root: NSView?) -> NativeTextView? {
        guard let root else { return nil }
        if let scrollView = root as? NSScrollView, let textView = scrollView.nativeTextView { return textView }
        for sub in root.subviews {
            if let found = findTextView(sub) { return found }
        }
        return nil
    }

    @Test("scrollRangeToVisible brings a range far below the viewport into view")
    func revealsFarRange() async {
        let (before, after) = await MainRunLoop.callout { () -> (CGFloat, CGFloat) in
            _ = NSApplication.shared
            let window = NSWindow(contentRect: NSRect(x: -30000, y: -30000, width: 700, height: 500),
                                  styleMask: [.borderless], backing: .buffered, defer: false)
            window.isReleasedWhenClosed = false
            defer { window.close() }
            window.contentView = NSHostingView(rootView: NativeTextViewWrapper(
                text: .constant(Self.document), configuration: .default, documentId: "reveal-no-column"
            ))
            window.orderFrontRegardless()
            MainRunLoop.spin()
            guard let textView = Self.findTextView(window.contentView),
                  let clip = textView.enclosingScrollView?.contentView else { return (0, 0) }
            let before = clip.bounds.minY
            let target = (textView.string as NSString).range(of: "Paragraph 180 ")
            textView.scrollRangeToVisible(target)
            MainRunLoop.spin()
            return (before, clip.bounds.minY)
        }
        #expect(before == 0)
        #expect(after > 1000, "the document scrolled down to paragraph 180")
    }
}
