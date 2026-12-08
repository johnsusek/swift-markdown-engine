//
//  MarkdownStyler+DocumentExtensions.swift
//  MarkdownEngine
//
//  How document extensions' constructs look. Each scan type conforms to
//  `DocumentScanStyling` in a file of its own beside this one; the helpers
//  here are the pieces they share.
//

import AppKit

/// The AppKit half of a `DocumentScan`.
protocol DocumentScanStyling {
    /// Appends the attributes of the scan's constructs that fall in `ctx`'s scope.
    func style(selection: NSRange?, ctx: MarkdownStyler.StylingContext, styled: inout [StyledRange])
}

extension NSAttributedString.Key {
    /// Text drawn in place of the source under it, the same UTF-16 length as
    /// that source. The text storage keeps the source; only the layout sees
    /// the replacement. A value shorter than its range repeats across it.
    static let displayReplacement = NSAttributedString.Key("MarkdownDisplayReplacement")
    /// The destination of a link a document extension draws, as written. A
    /// click hands it to the host as an inline link activation.
    static let linkDestination = NSAttributedString.Key("MarkdownLinkDestination")
}

extension MarkdownStyler {
    static func styleDocumentScans(
        _ scans: DocumentScans, selection: NSRange?, ctx: StylingContext, styled: inout [StyledRange]
    ) {
        for scan in scans.scans {
            (scan as? DocumentScanStyling)?.style(selection: selection, ctx: ctx, styled: &styled)
        }
    }

    /// `text` padded with zero-width spaces to the length of `range`, or nil
    /// when it is longer than the source it replaces.
    static func projectedText(_ text: String, in range: NSRange) -> String? {
        let padding = range.length - text.utf16.count
        guard padding >= 0 else { return nil }
        return text + String(repeating: "\u{200B}", count: padding)
    }

    /// Draws `image` at `size` on the one-character `anchor`, inline with the text.
    static func imageGlyph(_ image: NSImage, anchor: NSRange, size: NSSize, ctx: StylingContext) -> StyledRange {
        let source = ctx.nsText.substring(with: anchor)
        return (anchor, [
            .latexImage: image, .latexBounds: NSValue(rect: NSRect(origin: .zero, size: size)),
            .latexIsBlock: false, .foregroundColor: NSColor.clear, .font: ctx.latexMarkerFont,
            .kern: size.width + 4 - HeadingHelpers.textWidth(source, font: ctx.latexMarkerFont),
        ])
    }
}
