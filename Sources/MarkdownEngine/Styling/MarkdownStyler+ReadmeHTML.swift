import AppKit

extension MarkdownStyler {
  static func applyReadmeHTML(
    _ document: ReadmeHTML, selection: NSRange?, ctx: StylingContext, to styled: inout [StyledRange]
  ) {
    let active = document.activeRanges(for: selection)
    var hidden: [NSRange] = []
    var attributes: [StyledRange] = []

    for disclosure in document.disclosures where !ctx.outsideScope(disclosure.range) {
      guard let summary = disclosure.summary else { continue }

      let details = disclosure.details
      let revealsSource = active.contains(disclosure.range)
      let expanded = revealsSource || details.open.attributes["open"] != nil
      let font = NSFontManager.shared.convert(ctx.baseFont, toHaveTrait: .boldFontMask)
      attributes.append((summary.body, [.font: font]))

      if revealsSource {
        let markers = [details.open.range, details.close.range, summary.open.range, summary.close.range]
        attributes += markers.map { ($0, [.foregroundColor: ctx.configuration.theme.mutedText]) }
        continue
      }

      let before = NSRange(location: details.open.range.location, length: summary.open.range.location - details.open.range.location)
      hidden.append(before)
      hidden.append(summary.open.range)
      hidden.append(summary.close.range)

      if expanded {
        hidden.append(details.close.range)
      } else {
        let start = NSMaxRange(summary.close.range)
        hidden.append(NSRange(location: start, length: NSMaxRange(details.range) - start))
      }

      let symbol = expanded ? "chevron.down" : "chevron.right"
      if let image = NSImage(systemSymbolName: symbol, accessibilityDescription: nil) {
        let anchor = NSRange(location: summary.open.range.location, length: 1)
        let size = ctx.baseFont.pointSize * 0.65
        attributes.append(imageGlyph(image, anchor: anchor, size: NSSize(width: size, height: size), ctx: ctx))
      }
    }

    for span in document.spans where !ctx.outsideScope(span.range) {
      if active.contains(span.range) {
        attributes += [span.open.range, span.close.range].map { ($0, [.foregroundColor: ctx.configuration.theme.mutedText]) }
      } else {
        hidden += [span.open.range, span.close.range]
      }

      let content: [NSAttributedString.Key: Any]
      switch span.open.name {
      case "kbd":
        content = [.font: NSFont.monospacedSystemFont(ofSize: ctx.baseFont.pointSize, weight: .regular),
                   .backgroundColor: ctx.codeBackgroundColor]
      case "sub", "sup":
        let font = NSFontManager.shared.convert(ctx.baseFont, toSize: ctx.baseFont.pointSize * 0.75)
        let offset = ctx.baseFont.pointSize * (span.open.name == "sup" ? 0.33 : -0.20)
        content = [.font: font, .baselineOffset: offset]
      default:
        content = [.underlineStyle: NSUnderlineStyle.single.rawValue]
      }
      attributes.append((span.body, content))
    }

    for image in document.images where !ctx.outsideScope(image.range) {
      guard !active.contains(image.range), let src = image.tag.attributes["src"] else { continue }

      let requestedWidth = imageDimension(image.tag.attributes["width"])
      let request = EmbeddedImageRequest(name: src, requestedWidth: requestedWidth)
      let token = MarkdownToken(kind: .imageLink, range: image.range, contentRange: image.range, markerRanges: [])
      let asset = ctx.services.images.image(for: request) ?? missingReadmeImage(alt: image.tag.attributes["alt"], ctx: ctx)

      guard asset.size.width > 0, asset.size.height > 0 else { continue }

      let requestedHeight = imageDimension(image.tag.attributes["height"])
      let width = requestedWidth ?? requestedHeight.map { $0 * asset.size.width / asset.size.height } ?? asset.size.width
      let height = requestedHeight ?? width * asset.size.height / asset.size.width
      let container = ctx.layoutBridge?.firstTextContainer
      let availableWidth = container.map { $0.containerSize.width - 2 * $0.lineFragmentPadding } ?? 0
      let scale = min(1, (availableWidth > 0 ? availableWidth : ctx.configuration.imageEmbed.fallbackMaxWidth) / width)
      let displaySize = NSSize(width: width * scale, height: height * scale)
      let alignment: NSTextAlignment
      switch image.paragraph?.open.attributes["align"]?.lowercased() {
      case "center": alignment = .center
      case "right": alignment = .right
      default: alignment = .left
      }

      let spacing = ctx.configuration.imageEmbed.paragraphSpacing
      if appendRenderedStandaloneBlock(
        for: token, rawContent: ctx.nsText.substring(with: image.range), image: asset,
        imageBounds: NSRect(origin: .zero, size: displaySize), paragraphSpacingBefore: spacing, paragraphSpacing: spacing,
        alignment: alignment, mode: .collapsedSource(markerTexts: []), ctx: ctx, attrs: &attributes
      ) { continue }

      hidden.append(image.range)
      let lineScale = min(1, ctx.baseDefaultLineHeight / displaySize.height)
      let inlineSize = NSSize(width: displaySize.width * lineScale, height: displaySize.height * lineScale)
      let anchor = NSRange(location: image.tag.range.location, length: 1)
      attributes.append(imageGlyph(asset, anchor: anchor, size: inlineSize, ctx: ctx))
    }

    let masks = mergedHTMLRanges(hidden)
    var collapsedParagraphs: [NSRange] = []

    for range in masks {
      ctx.nsText.enumerateSubstrings(in: range, options: [.byParagraphs, .substringNotRequired]) { _, _, enclosing, _ in
        let paragraph = ctx.nsText.paragraphRange(for: NSRange(location: enclosing.location, length: 0))
        if range.location <= paragraph.location, NSMaxRange(paragraph) <= NSMaxRange(range) {
          collapsedParagraphs.append(paragraph)
        }
      }
    }

    let collapsed = mergedHTMLRanges(collapsedParagraphs)
    if !collapsed.isEmpty {
      styled = withoutCollapsedParagraphs(styled, collapsed: collapsed)
      attributes = withoutCollapsedParagraphs(attributes, collapsed: collapsed)
    }

    for range in masks {
      let font = ctx.latexMarkerFont
      let text = ctx.nsText.substring(with: range)
      styled.append((range, [.font: font, .foregroundColor: NSColor.clear, .kern: -hiddenRunKern(text, font: font), .spellingState: 0]))
    }

    if !collapsed.isEmpty {
      let style = NSMutableParagraphStyle()
      style.maximumLineHeight = 0.1
      style.lineBreakMode = .byClipping
      styled += collapsed.map { ($0, [.paragraphStyle: style]) }
    }

    styled += attributes
  }

  private static func withoutCollapsedParagraphs(_ styled: [StyledRange], collapsed: [NSRange]) -> [StyledRange] {
    styled.flatMap { range, attrs -> [StyledRange] in
      var retained: [StyledRange] = []
      var start = range.location
      let end = NSMaxRange(range)

      for mask in collapsed where NSMaxRange(mask) > start {
        if mask.location >= end { break }
        if start < mask.location { retained.append((NSRange(location: start, length: mask.location - start), attrs)) }
        start = max(start, NSMaxRange(mask))
      }

      if start < end { retained.append((NSRange(location: start, length: end - start), attrs)) }
      return retained
    }
  }

  private static func mergedHTMLRanges(_ ranges: [NSRange]) -> [NSRange] {
    var merged: [NSRange] = []
    for range in ranges.sorted(by: { $0.location < $1.location }) where range.length > 0 {
      if let last = merged.last, NSMaxRange(last) >= range.location {
        merged[merged.count - 1] = NSUnionRange(last, range)
      } else {
        merged.append(range)
      }
    }
    return merged
  }

  private static func imageDimension(_ value: String?) -> CGFloat? {
    guard let value, let number = Double(value), number.isFinite, number > 0 else { return nil }
    return min(4096, CGFloat(number))
  }

  private static func imageGlyph(_ image: NSImage, anchor: NSRange, size: NSSize, ctx: StylingContext) -> StyledRange {
    let source = ctx.nsText.substring(with: anchor)
    return (anchor, [
      .latexImage: image, .latexBounds: NSValue(rect: NSRect(origin: .zero, size: size)),
      .latexIsBlock: false, .foregroundColor: NSColor.clear, .font: ctx.latexMarkerFont,
      .kern: size.width + 4 - HeadingHelpers.textWidth(source, font: ctx.latexMarkerFont)
    ])
  }

  private static func missingReadmeImage(alt: String?, ctx: StylingContext) -> NSImage {
    let text = (alt?.isEmpty == false ? alt : nil) ?? "Image unavailable"
    let label = NSAttributedString(string: text, attributes: [
      .font: ctx.baseFont, .foregroundColor: ctx.configuration.theme.mutedText
    ])
    let size = NSSize(width: ceil(label.size().width) + 12, height: ceil(label.size().height) + 8)
    return NSImage(size: size, flipped: true) { rect in
      NSColor.quaternaryLabelColor.withAlphaComponent(0.15).setFill()
      NSBezierPath(roundedRect: rect, xRadius: 4, yRadius: 4).fill()
      label.draw(at: NSPoint(x: 6, y: 4))
      return true
    }
  }
}
