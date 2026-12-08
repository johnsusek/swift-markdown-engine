//
//  MarkdownImageFitTests.swift
//  MarkdownEngineTests
//
//  A standalone image refits when the column narrows or widens, and when
//  the text insets change, and returns to its natural size.
//

import AppKit
import SwiftUI
import Testing
@testable import MarkdownEngine

@MainActor
struct MarkdownImageFitTests {
    private struct Images: EmbeddedImageProvider {
        func image(for reference: EmbeddedImageRequest) -> NSImage? {
            NSImage(size: NSSize(width: 480, height: 240))
        }

        func fingerprint() -> AnyHashable { "test image" }
    }

    @Test(arguments: [
        ("![photo](photo.png)", CGFloat(480)),
        ("![[photo|360]]", CGFloat(360)),
    ])
    func imagesFitAfterResize(_ source: String, naturalWidth: CGFloat) throws {
        _ = NSApplication.shared
        let coordinator = NativeTextViewCoordinator(
            text: .constant(""), fontName: NSFont.systemFont(ofSize: 14).fontName, fontSize: 14,
            isWikiLinkActive: .constant(false), onLinkClick: nil, onInlineSelectionChange: nil
        )
        var configuration = MarkdownEditorConfiguration.default
        configuration.services.images = Images()
        coordinator.configuration = configuration

        let frame = NSRect(x: 0, y: 0, width: 600, height: 450)
        let editor = NativeTextView(frame: frame)
        let layout = try #require(editor.textLayoutManager)
        let bridge = LayoutBridge(layout)
        editor.layoutBridge = bridge
        coordinator.layoutBridge = bridge
        editor.textContainer?.widthTracksTextView = true
        editor.textContainer?.lineFragmentPadding = 0
        editor.textContainerInset = NSSize(width: 24, height: 10)
        editor.configuration = configuration
        editor.delegate = coordinator
        coordinator.textView = editor

        let scrollView = ClampedScrollView(frame: frame)
        let container = NativeTextViewContainer(frame: frame)
        container.textView = editor
        container.addSubview(editor)
        scrollView.documentView = container

        let document = "Start\n\n" + source + "\n\nEnd"
        coordinator.rebuildTextStorageAndStyle(editor, from: document)
        let imageRange = (editor.string as NSString).paragraphRange(for: NSRange(location: 7, length: 1))

        func imageSize() throws -> NSSize {
            var size: NSSize?
            editor.textStorage?.enumerateAttribute(.latexBounds, in: imageRange) { value, _, stop in
                guard let bounds = value as? NSValue else { return }

                size = bounds.rectValue.size
                stop.pointee = true
            }
            return try #require(size)
        }

        #expect(try imageSize() == NSSize(width: naturalWidth, height: naturalWidth / 2))

        container.setFrameSize(NSSize(width: 248, height: 450))
        editor.flushPendingTableWidthChangeUpdate()
        #expect(try imageSize() == NSSize(width: 200, height: 100))

        editor.textContainerInset = NSSize(width: 34, height: 10)
        editor.scheduleWidthChangeUpdate()
        editor.flushPendingTableWidthChangeUpdate()
        #expect(try imageSize() == NSSize(width: 180, height: 90))

        container.setFrameSize(frame.size)
        editor.flushPendingTableWidthChangeUpdate()
        #expect(try imageSize() == NSSize(width: naturalWidth, height: naturalWidth / 2))
        #expect(editor.string == document)
    }

    private struct SizedImages: EmbeddedImageProvider {
        func image(for reference: EmbeddedImageRequest) -> NSImage? {
            NSImage(size: reference.name == "wide.png" ? NSSize(width: 480, height: 240) : NSSize(width: 160, height: 80))
        }

        func fingerprint() -> AnyHashable { "sized images" }
    }

    @Test func onlyImagesWiderThanEitherColumnRefit() throws {
        _ = NSApplication.shared
        let coordinator = NativeTextViewCoordinator(
            text: .constant(""), fontName: NSFont.systemFont(ofSize: 14).fontName, fontSize: 14,
            isWikiLinkActive: .constant(false), onLinkClick: nil, onInlineSelectionChange: nil
        )
        var configuration = MarkdownEditorConfiguration.default
        configuration.services.images = SizedImages()
        coordinator.configuration = configuration

        let frame = NSRect(x: 0, y: 0, width: 600, height: 450)
        let editor = NativeTextView(frame: frame)
        let layout = try #require(editor.textLayoutManager)
        let bridge = LayoutBridge(layout)
        editor.layoutBridge = bridge
        coordinator.layoutBridge = bridge
        editor.textContainer?.widthTracksTextView = true
        editor.textContainer?.lineFragmentPadding = 0
        editor.textContainerInset = NSSize(width: 24, height: 10)
        editor.configuration = configuration
        editor.delegate = coordinator
        coordinator.textView = editor

        let scrollView = ClampedScrollView(frame: frame)
        let container = NativeTextViewContainer(frame: frame)
        container.textView = editor
        container.addSubview(editor)
        scrollView.documentView = container

        let document = "Start\n\n![wide](wide.png)\n\n![narrow](narrow.png)\n\nEnd"
        coordinator.rebuildTextStorageAndStyle(editor, from: document)
        let text = editor.string as NSString

        func width(of name: String) throws -> CGFloat {
            let paragraph = text.paragraphRange(for: text.range(of: name))
            var width: CGFloat?
            editor.textStorage?.enumerateAttribute(.latexBounds, in: paragraph) { value, _, stop in
                guard let bounds = value as? NSValue else { return }

                width = bounds.rectValue.width
                stop.pointee = true
            }
            return try #require(width)
        }

        for (frameWidth, wide) in [(CGFloat(248), CGFloat(200)), (CGFloat(400), CGFloat(352)), (CGFloat(600), CGFloat(480)), (CGFloat(180), CGFloat(132))] {
            container.setFrameSize(NSSize(width: frameWidth, height: 450))
            editor.flushPendingTableWidthChangeUpdate()
            #expect(try width(of: "wide.png") == wide)
            #expect(try width(of: "narrow.png") == min(160, wide))
        }

        container.setFrameSize(frame.size)
        editor.flushPendingTableWidthChangeUpdate()
        #expect(try width(of: "narrow.png") == 160)
    }

    @Test func aScopeOfSeparateParagraphsLeavesTheImagesBetweenThemAlone() {
        let source = "![photo](photo.png)\n\n![photo](photo.png)\n\n![photo](photo.png)"
        let text = source as NSString
        let first = text.paragraphRange(for: NSRange(location: 0, length: 0))
        let last = text.paragraphRange(for: NSRange(location: text.length - 1, length: 0))
        var configuration = MarkdownEditorConfiguration.default
        configuration.services.images = Images()

        let styled = MarkdownStyler.styleAttributes(
            text: source, fontName: NSFont.systemFont(ofSize: 14).fontName, fontSize: 14,
            caretLocation: -1, activeTokenIndices: [], scopedRanges: [first, last], configuration: configuration
        )
        let images = styled.filter { $0.attributes[.latexImage] != nil }.map(\.range)
        #expect(images.count == 2)
        #expect(images.allSatisfy { NSIntersectionRange($0, first).length > 0 || NSIntersectionRange($0, last).length > 0 })
    }
}
