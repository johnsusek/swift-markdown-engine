import AppKit
import SwiftUI
import Testing
@testable import MarkdownEngine

@MainActor
struct ReadmeHTMLTests {
  private struct Images: EmbeddedImageProvider {
    func image(for reference: EmbeddedImageRequest) -> NSImage? {
      guard reference.name == "docs/icon.png" else { return nil }

      return NSImage(size: NSSize(width: 256, height: 256))
    }

    func fingerprint() -> AnyHashable { 0 }
  }

  @Test func sourceAndImageDimensionsSurviveEditingAndUndo() {
    let source = """
    <p align="center"><img src="docs/icon.png" width="128" height="128" alt="Theseus app icon"></p>

    Text.
    """
    let (coordinator, editor) = makeEditor(source)
    let sourceRange = (source as NSString).range(of: "<p")
    let size = editor.textStorage?.attribute(.latexBounds, at: sourceRange.location, effectiveRange: nil) as? NSValue
    let paragraph = editor.textStorage?.attribute(.paragraphStyle, at: sourceRange.location, effectiveRange: nil) as? NSParagraphStyle
    #expect(size?.rectValue.size == NSSize(width: 128, height: 128))
    #expect(paragraph?.alignment == .center)
    #expect(editor.string == source)

    let width = (source as NSString).range(of: "128")
    editor.setSelectedRange(width)
    #expect(editor.textStorage?.attribute(.latexBounds, at: sourceRange.location, effectiveRange: nil) == nil)
    editor.insertText("96", replacementRange: width)
    #expect(coordinator.lastComputedStorage == source.replacingOccurrences(of: "width=\"128\"", with: "width=\"96\""))
    editor.undoManager?.undo()
    #expect(editor.string == source)
    // AppKit's headless undo can skip its delegate notification.
    if coordinator.lastComputedStorage != editor.string { editor.didChangeText() }
    #expect(coordinator.lastComputedStorage == source)
  }

  @Test func caretRevealsAndRecollapsesDetails() {
    let source = """
    Start.

    <details>
    <summary>Setup</summary>

    **Body** with <kbd>Tab</kbd>.

    </details>

    End.
    """
    let (coordinator, editor) = makeEditor(source)
    let body = (source as NSString).range(of: "Body")
    let key = (source as NSString).range(of: "<kbd>")
    let initialBounds = editor.textStorage?.attribute(.paragraphStyle, at: body.location, effectiveRange: nil) as? NSParagraphStyle
    #expect(initialBounds?.maximumLineHeight == 0.1)

    editor.setSelectedRange(NSRange(location: key.location + 1, length: 0))
    let revealedBounds = editor.textStorage?.attribute(.paragraphStyle, at: body.location, effectiveRange: nil) as? NSParagraphStyle
    let revealedFont = editor.textStorage?.attribute(.font, at: key.location, effectiveRange: nil) as? NSFont
    #expect(revealedBounds?.maximumLineHeight != 0.1)
    #expect(revealedFont?.pointSize == 14)

    editor.setSelectedRange(NSRange(location: source.utf16.count - 1, length: 0))
    let recollapsedBounds = editor.textStorage?.attribute(.paragraphStyle, at: body.location, effectiveRange: nil) as? NSParagraphStyle
    #expect(recollapsedBounds?.maximumLineHeight == 0.1)
    #expect(coordinator.lastComputedStorage == source)
  }

  @Test func codeAndEscapesStayLiteral() {
    let source = """
    `<kbd>literal</kbd>`, \\<sup>escaped</sup>, and H<sub>2</sub>O.

    ```html
    <img src="docs/icon.png">
    ```
    """
    let tokens = MarkdownTokenizer.parseTokensViaAST(in: source)
    let document = ReadmeHTML(source as NSString, tokens: tokens)
    #expect(document.images.isEmpty)
    #expect(document.spans.map(\.open.name) == ["sub"])
  }

  private func makeEditor(_ source: String, selection: Int = 0) -> (NativeTextViewCoordinator, NativeTextView) {
    _ = NSApplication.shared
    let coordinator = NativeTextViewCoordinator(
      text: .constant(""), fontName: NSFont.systemFont(ofSize: 14).fontName, fontSize: 14,
      isWikiLinkActive: .constant(false), onLinkClick: nil, onInlineSelectionChange: nil
    )
    var configuration = MarkdownEditorConfiguration.default
    configuration.rendersReadmeHTML = true
    configuration.services.images = Images()
    coordinator.configuration = configuration
    let editor = NativeTextView(frame: NSRect(x: 0, y: 0, width: 600, height: 400))
    editor.configuration = configuration
    editor.isEditable = true
    editor.allowsUndo = true
    editor.delegate = coordinator
    coordinator.textView = editor
    coordinator.rebuildTextStorageAndStyle(editor, from: source, restoring: NSRange(location: selection, length: 0))
    return (coordinator, editor)
  }
}
