//
//  MarkdownStyler+Emoji.swift
//  MarkdownEngine
//
//  An emoji shortcode shows its emoji through `.displayReplacement`, padded
//  to the shortcode's length. An image emoji, or an emoji longer than its
//  shortcode, hides the shortcode and draws as an image on its first character.
//

import AppKit

extension EmojiScan: DocumentScanStyling {
    func style(selection: NSRange?, ctx: MarkdownStyler.StylingContext, styled: inout [StyledRange]) {
        guard !emojis.isEmpty else { return }
        let active = activeRanges(for: selection)
        // A detected URL can hold a colon pair (`https://a.b/:x:`); leave those
        // as the link they are. A Markdown link's own label is not one of them,
        // nor is a link another document extension drew.
        let labels = Set(ctx.tokens.filter { $0.kind == .link }.map(\.contentRange))
        let detectedLinks = styled.compactMap { range, attributes -> NSRange? in
            attributes[.link] != nil && attributes[.linkDestination] == nil && !labels.contains(range) ? range : nil
        }

        for emoji in emojis where !active.contains(emoji.range) && !ctx.outsideScope(emoji.range) {
            if detectedLinks.contains(where: { NSIntersectionRange($0, emoji.range).length > 0 }) { continue }
            if !emoji.value.hasPrefix("https://"), let display = MarkdownStyler.projectedText(emoji.value, in: emoji.range) {
                styled.append((emoji.range, [.displayReplacement: display, .kern: 0, .spellingState: 0]))
                continue
            }
            guard let image = Self.image(emoji.value, ctx: ctx) else { continue }
            let font = ctx.latexMarkerFont
            let marker = ctx.nsText.substring(with: emoji.range)
            styled.append((emoji.range, [
                .font: font, .foregroundColor: NSColor.clear,
                .kern: -MarkdownStyler.hiddenRunKern(marker, font: font), .spellingState: 0,
            ]))
            let size = ctx.baseFont.pointSize
            let anchor = NSRange(location: emoji.range.location, length: 1)
            styled.append(MarkdownStyler.imageGlyph(image, anchor: anchor, size: NSSize(width: size, height: size), ctx: ctx))
        }
    }

    /// The image for an `https://` value, or the emoji drawn as one when it
    /// is longer than its shortcode and cannot replace it in place.
    private static func image(_ value: String, ctx: MarkdownStyler.StylingContext) -> NSImage? {
        if value.hasPrefix("https://") {
            return ctx.services.images.image(for: EmbeddedImageRequest(name: value))
        }
        let glyph = NSAttributedString(string: value, attributes: [.font: ctx.baseFont])
        return NSImage(size: glyph.size(), flipped: true) { _ in
            glyph.draw(at: .zero)
            return true
        }
    }
}
