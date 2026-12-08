//
//  MarkdownStyler+HTML.swift
//  MarkdownEngine
//
//  How `HTMLExtension`'s elements look. Tags hide; what they hold takes the
//  style the tag names. A line holding nothing but a tag collapses, so a tag
//  on a line of its own leaves no blank line behind. Images and tables draw
//  as blocks, the way their Markdown counterparts do, and a closed
//  `<details>` collapses its body behind a chevron.
//

import AppKit

extension HTMLScan: DocumentScanStyling {
    func style(selection: NSRange?, ctx: MarkdownStyler.StylingContext, styled: inout [StyledRange]) {
        guard !markers.isEmpty else { return }
        let active = activeRanges(for: selection)
        let theme = ctx.configuration.theme
        // Source drawn at zero width, and attributes applied after the masks
        // so a hidden run cannot overwrite them.
        var hidden: [NSRange] = []
        var attributes: [StyledRange] = []
        var hiddenComments: [NSRange] = []

        for comment in comments where !ctx.outsideScope(comment) {
            if active.contains(comment) {
                styled.append((comment, [.font: ctx.baseFont, .foregroundColor: theme.mutedText]))
            } else {
                hiddenComments.append(Self.standaloneMarkerRange(comment, text: ctx.nsText))
            }
        }

        for lineBreak in breaks where !ctx.outsideScope(lineBreak) && !active.contains(lineBreak) {
            hidden.append(lineBreak)
            // At the end of its line the source's own line break does the
            // work, and a separator there would add an empty line.
            if Self.endsLine(NSMaxRange(lineBreak), in: ctx.nsText) { continue }
            // The tag's last character lays out as a line separator.
            let separator = NSRange(location: NSMaxRange(lineBreak) - 1, length: 1)
            attributes.append((separator, [.displayReplacement: "\u{2028}"]))
        }

        for list in lists where !ctx.outsideScope(list.range) && !active.contains(list.range) {
            styleList(list, ctx: ctx, hidden: &hidden, attributes: &attributes)
        }

        for disclosure in disclosures where !ctx.outsideScope(disclosure.range) {
            styleDisclosure(
                disclosure, active: active, collapses: selection != nil, ctx: ctx,
                hidden: &hidden, attributes: &attributes, styled: &styled
            )
        }

        for container in containers where !ctx.outsideScope(container.range) {
            for marker in [container.open.range, container.close.range] {
                if active.contains(marker) {
                    styled.append((marker, [.foregroundColor: theme.mutedText]))
                } else {
                    hidden.append(Self.standaloneMarkerRange(marker, text: ctx.nsText))
                }
            }
            guard let alignment = Self.alignment(container.alignment) else { continue }
            // Styles already here keep their spacing and take the alignment. Plain text has none yet,
            // so it gets one below them all, and blocks styled after this loop set their own.
            let paragraphs = ctx.nsText.paragraphRange(for: container.range)
            styled = Self.realigned(styled, in: paragraphs, to: alignment)
            styled.insert((paragraphs, [.paragraphStyle: Self.alignedParagraphStyle(alignment, ctx: ctx)]), at: 0)
        }

        styleTextElements(active: active, ctx: ctx, hidden: &hidden, styled: &styled)

        for image in images where !ctx.outsideScope(image.range) && !active.contains(image.range) {
            styleImage(image, ctx: ctx, hidden: &hidden, attributes: &attributes, styled: &styled)
        }

        if !hiddenComments.isEmpty {
            let comments = Self.merged(hiddenComments)
            styled = Self.withoutCollapsedParagraphs(styled, collapsed: comments)
            attributes = Self.withoutCollapsedParagraphs(attributes, collapsed: comments)
            hidden += comments
        }
        let masks = Self.merged(hidden)

        // A paragraph that is all mask collapses to nothing.
        var collapsedParagraphs: [NSRange] = []
        for range in masks {
            ctx.nsText.enumerateSubstrings(in: range, options: [.byParagraphs, .substringNotRequired]) { _, _, enclosing, _ in
                let paragraph = ctx.nsText.paragraphRange(for: NSRange(location: enclosing.location, length: 0))
                if range.location <= paragraph.location, NSMaxRange(paragraph) <= NSMaxRange(range) {
                    collapsedParagraphs.append(paragraph)
                }
            }
        }
        let collapsed = Self.merged(collapsedParagraphs)
        if !collapsed.isEmpty {
            styled = Self.withoutCollapsedParagraphs(styled, collapsed: collapsed)
            attributes = Self.withoutCollapsedParagraphs(attributes, collapsed: collapsed)
        }

        for range in masks {
            let font = ctx.latexMarkerFont
            let text = ctx.nsText.substring(with: range)
            styled.append((range, [
                .font: font, .foregroundColor: NSColor.clear,
                .kern: -MarkdownStyler.hiddenRunKern(text, font: font), .spellingState: 0,
            ]))
        }
        if !collapsed.isEmpty {
            let style = NSMutableParagraphStyle()
            style.maximumLineHeight = 0.1
            style.lineBreakMode = .byClipping
            styled += collapsed.map { ($0, [.paragraphStyle: style]) }
        }
        styled += attributes
        styled += styleTables(selection: selection, ctx: ctx)
    }

    // MARK: - Elements

    /// `collapses` is false in a read-only editor: nothing there could open
    /// a closed `<details>` again, so it shows its body.
    private func styleDisclosure(
        _ disclosure: Disclosure, active: Set<NSRange>, collapses: Bool, ctx: MarkdownStyler.StylingContext,
        hidden: inout [NSRange], attributes: inout [StyledRange], styled: inout [StyledRange]
    ) {
        guard let summary = disclosure.summary else { return }
        let details = disclosure.details
        let revealsSource = active.contains(disclosure.range)
        let expanded = revealsSource || !collapses || details.open.attributes["open"] != nil
        styled.append((summary.body, [.font: NSFontManager.shared.convert(ctx.baseFont, toHaveTrait: .boldFontMask)]))

        if revealsSource {
            let markers = [details.open.range, details.close.range, summary.open.range, summary.close.range]
            styled += markers.map { ($0, [.foregroundColor: ctx.configuration.theme.mutedText]) }
            return
        }

        hidden.append(NSRange(location: details.open.range.location, length: summary.open.range.location - details.open.range.location))
        hidden.append(summary.open.range)
        hidden.append(summary.close.range)
        if expanded {
            hidden.append(details.close.range)
        } else {
            let start = NSMaxRange(summary.close.range)
            hidden.append(NSRange(location: start, length: NSMaxRange(details.range) - start))
        }

        // A bare symbol is a template image, which draws black in either appearance.
        let symbol = expanded ? "chevron.down" : "chevron.right"
        if let image = NSImage(systemSymbolName: symbol, accessibilityDescription: nil)?
            .withSymbolConfiguration(.init(paletteColors: [ctx.configuration.theme.bodyText])) {
            let anchor = NSRange(location: summary.open.range.location, length: 1)
            let size = ctx.baseFont.pointSize * 0.65
            attributes.append(MarkdownStyler.imageGlyph(image, anchor: anchor, size: NSSize(width: size, height: size), ctx: ctx))
        }
    }

    private func styleTextElements(
        active: Set<NSRange>, ctx: MarkdownStyler.StylingContext, hidden: inout [NSRange], styled: inout [StyledRange]
    ) {
        guard textElements.contains(where: { !ctx.outsideScope($0.range) }) else { return }

        let theme = ctx.configuration.theme
        // An inline element changes the fonts under it (a heading's,
        // Markdown bold, an enclosing element's) and does not start again
        // from the body font. `pending` is every font styled so far, the
        // earliest last, each with its place in the output; `open` holds the
        // ones that reach the element in hand. Elements come in order, so
        // each font is visited once and not once per element.
        var pending = styled.enumerated().compactMap { order, entry in
            (entry.attributes[.font] as? NSFont).map { (range: entry.range, font: $0, order: order) }
        }.sorted { $0.range.location > $1.range.location }
        var open: [(range: NSRange, font: NSFont, order: Int)] = []
        var order = styled.count

        for element in textElements where !ctx.outsideScope(element.range) {
            let markers = [element.open.range, element.close.range]
            if active.contains(element.range) {
                styled += markers.map { ($0, [.foregroundColor: theme.mutedText]) }
            } else if element.isBlock {
                hidden += markers.map { Self.standaloneMarkerRange($0, text: ctx.nsText) }
            } else {
                hidden += markers
            }

            if element.isBlock {
                let paragraphRange = ctx.nsText.paragraphRange(for: element.range)
                let alignment = Self.alignment(element.open.attributes["align"] ?? alignment(at: element.range))
                if let level = element.headingLevel {
                    let height = ceil(ctx.baseFont.ascender - ctx.baseFont.descender + ctx.baseFont.leading)
                    let heading = HeadingHelpers.presentation(
                        level: level, baseFont: ctx.baseFont, configuration: ctx.configuration.headings,
                        paragraphSpacing: ceil(height * ctx.configuration.paragraph.spacingFactor)
                    )
                    if let alignment { heading.paragraph.alignment = alignment }
                    styled.append((paragraphRange, [.paragraphStyle: heading.paragraph]))
                    styled.append((element.body, [.font: heading.font]))
                    open.append((element.body, heading.font, order))
                    order += 1
                } else if let alignment {
                    styled.append((paragraphRange, [.paragraphStyle: Self.alignedParagraphStyle(alignment, ctx: ctx)]))
                }
                continue
            }

            if element.open.name == "a" {
                if !active.contains(element.range), let href = element.open.attributes["href"], let url = Self.safeLink(href) {
                    styled.append((element.body, [
                        .link: url, .linkDestination: href.trimmingCharacters(in: .whitespacesAndNewlines),
                        .underlineStyle: NSUnderlineStyle.single.rawValue, .foregroundColor: theme.link,
                    ]))
                }
                continue
            }

            let body = element.body
            while let next = pending.last, next.range.location < NSMaxRange(body) {
                open.append(pending.removeLast())
            }
            open.removeAll { NSMaxRange($0.range) <= body.location }
            // Later fonts win, as they do when the attributes are applied.
            let under = open.filter { NSIntersectionRange($0.range, body).length > 0 }.sorted { $0.order < $1.order }
            for run in Self.fontRuns(in: body, under: under.map { ($0.range, $0.font) }, base: ctx.baseFont) {
                let content = Self.inlineAttributes(element.open.name, font: run.font, ctx: ctx)
                if let font = content[.font] as? NSFont {
                    open.append((run.range, font, order))
                    order += 1
                }
                styled.append((run.range, content))
            }
        }
    }

    private func styleImage(
        _ image: Image, ctx: MarkdownStyler.StylingContext,
        hidden: inout [NSRange], attributes: inout [StyledRange], styled: inout [StyledRange]
    ) {
        let appearance = ctx.layoutBridge?.firstTextContainer?.textView?.effectiveAppearance ?? NSApp.effectiveAppearance
        guard let src = image.source(dark: appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua) else { return }

        let availableWidth = ctx.configuration.imageEmbed.maxWidth(in: ctx.layoutBridge?.firstTextContainer)
        let requestedWidth = Self.dimension(image.tag.attributes["width"], of: availableWidth)
        // Like a Markdown image that has not loaded, the source stays in view, dimmed.
        guard let asset = ctx.services.images.image(for: EmbeddedImageRequest(name: src, requestedWidth: requestedWidth)),
              asset.size.width > 0, asset.size.height > 0 else {
            styled.append((image.range, [.foregroundColor: ctx.configuration.theme.mutedText]))
            return
        }

        let requestedHeight = Self.dimension(image.tag.attributes["height"])
        let width = requestedWidth ?? requestedHeight.map { $0 * asset.size.width / asset.size.height } ?? asset.size.width
        let height = requestedHeight ?? width * asset.size.height / asset.size.width
        let scale = min(1, availableWidth / width)
        let displaySize = NSSize(width: width * scale, height: height * scale)
        var link: [NSAttributedString.Key: Any] = [:]
        if let href = image.link?.open.attributes["href"], let url = Self.safeLink(href) {
            link = [.link: url, .linkDestination: href.trimmingCharacters(in: .whitespacesAndNewlines)]
        }

        // The tag's source sits under the image; its words are not prose.
        attributes.append((image.range, [.spellingState: 0]))
        let token = MarkdownToken(kind: .imageLink, range: image.range, contentRange: image.range, markerRanges: [])
        let spacing = ctx.configuration.imageEmbed.paragraphSpacing
        if MarkdownStyler.appendRenderedStandaloneBlock(
            for: token, rawContent: ctx.nsText.substring(with: image.range), image: asset,
            imageBounds: NSRect(origin: .zero, size: displaySize), paragraphSpacingBefore: spacing, paragraphSpacing: spacing,
            alignment: Self.alignment(image.paragraph?.alignment ?? alignment(at: image.range)) ?? .left,
            mode: .collapsedSource(markerTexts: []), ctx: ctx, attrs: &attributes
        ) {
            if !link.isEmpty { attributes.append((image.range, link)) }
            return
        }

        // Not alone on its line: an inline image at the line's height.
        hidden.append(image.range)
        let lineScale = min(1, ctx.baseDefaultLineHeight / displaySize.height)
        let inlineSize = NSSize(width: displaySize.width * lineScale, height: displaySize.height * lineScale)
        let anchor = NSRange(location: image.tag.range.location, length: 1)
        attributes.append(MarkdownStyler.imageGlyph(asset, anchor: anchor, size: inlineSize, ctx: ctx))
        if !link.isEmpty { attributes.append((anchor, link)) }
    }

    private func styleList(
        _ list: HTMLList, ctx: MarkdownStyler.StylingContext, hidden: inout [NSRange], attributes: inout [StyledRange]
    ) {
        for container in list.containers {
            hidden += [container.open.range, container.close.range].map { Self.standaloneMarkerRange($0, text: ctx.nsText) }
        }

        var previousParagraph: Int?
        for item in list.items {
            let opening = item.element.open.range
            let paragraph = ctx.nsText.paragraphRange(for: opening).location
            // Items on one source line still start lines of their own.
            if previousParagraph == paragraph {
                attributes.append((NSRange(location: opening.location, length: 1), [.displayReplacement: "\u{2028}"]))
            }
            previousParagraph = paragraph
            hidden += [opening, Self.standaloneMarkerRange(item.element.close.range, text: ctx.nsText)]

            // The marker draws on the open tag's last character, kerned to the marker's width.
            let marker = String(repeating: "  ", count: item.depth) + item.marker
            let anchor = NSRange(location: NSMaxRange(opening) - 1, length: 1)
            let width = HeadingHelpers.textWidth(marker + " ", font: ctx.baseFont)
            let slot = HeadingHelpers.textWidth(ctx.nsText.substring(with: anchor), font: ctx.latexMarkerFont)
            attributes.append((anchor, [.orderedMarker: marker, .kern: width - slot]))
        }
    }

    private func styleTables(selection: NSRange?, ctx: MarkdownStyler.StylingContext) -> [StyledRange] {
        let collapsed = collapsedRanges(for: selection)
        var attributes: [StyledRange] = []
        var occurrences: [Int: Int] = [:]
        for table in tables {
            let source = ctx.nsText.substring(with: table.range)
            let hash = MarkdownStyler.stableTableContentHash(for: source)
            let occurrence = occurrences[hash, default: 0]
            occurrences[hash] = occurrence + 1
            if ctx.outsideScope(table.range)
                || selection.map({ DocumentScans.selection($0, touches: table.range) }) == true
                || collapsed.contains(where: { NSIntersectionRange($0, table.range).length > 0 }) { continue }
            let token = MarkdownToken(kind: .table, range: table.range, contentRange: table.range, markerRanges: [])
            _ = MarkdownStyler.appendTableBlock(
                token: token, source: source, model: table.model, occurrenceIndex: occurrence, ctx: ctx, attrs: &attributes
            )
        }
        return attributes
    }

    // MARK: - Helpers

    private typealias FontRun = (range: NSRange, font: NSFont)

    /// `range` cut into runs of one font each. `covering` holds the fonts that
    /// reach into it: where several overlap the last one wins, and what none
    /// of them covers has `base`.
    private static func fontRuns(in range: NSRange, under covering: [FontRun], base: NSFont) -> [FontRun] {
        guard !covering.isEmpty else { return [(range, base)] }

        let edges = covering.flatMap { [max($0.range.location, range.location), min(NSMaxRange($0.range), NSMaxRange(range))] }
        let cuts = Set(edges + [range.location, NSMaxRange(range)]).sorted()
        var runs: [FontRun] = []
        for (start, end) in zip(cuts, cuts.dropFirst()) {
            let font = covering.last { NSLocationInRange(start, $0.range) }?.font ?? base
            if let last = runs.last, last.font == font {
                runs[runs.count - 1].range.length += end - start
            } else {
                runs.append((NSRange(location: start, length: end - start), font))
            }
        }
        return runs
    }

    /// `range`'s whole paragraph when nothing else is on it, so the line goes too.
    private static func standaloneMarkerRange(_ range: NSRange, text: NSString) -> NSRange {
        let paragraph = text.paragraphRange(for: range)
        let outside = NSMutableString(string: text.substring(with: paragraph))
        outside.deleteCharacters(in: NSRange(location: range.location - paragraph.location, length: range.length))
        return (outside as String).trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? paragraph : range
    }

    /// Only links a README could mean; `javascript:` and the like stay text.
    private static func safeLink(_ href: String) -> URL? {
        let href = href.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !href.isEmpty, let url = URL(string: href) else { return nil }
        if let scheme = url.scheme?.lowercased(), !["http", "https", "mailto", "file"].contains(scheme) { return nil }
        return href.hasPrefix("//") ? URL(string: "https:" + href) : url
    }

    private static func alignment(_ value: String?) -> NSTextAlignment? {
        switch value?.lowercased() {
        case "left": return .left
        case "center": return .center
        case "right": return .right
        case "justify": return .justified
        default: return nil
        }
    }

    private static func inlineAttributes(_ name: String, font: NSFont, ctx: MarkdownStyler.StylingContext) -> [NSAttributedString.Key: Any] {
        switch name {
        case "kbd", "code":
            return [.font: NSFont.monospacedSystemFont(ofSize: font.pointSize, weight: .regular), .backgroundColor: ctx.codeBackgroundColor]
        case "b", "strong":
            return [.font: HeadingHelpers.adding(.bold, to: font)]
        case "i", "em":
            return [.font: HeadingHelpers.adding(.italic, to: font)]
        case "sub", "sup", "small":
            let smaller = NSFontManager.shared.convert(font, toSize: font.pointSize * 0.75)
            if name == "small" { return [.font: smaller] }
            return [.font: smaller, .baselineOffset: font.pointSize * (name == "sup" ? 0.33 : -0.20)]
        case "del", "s", "strike":
            return [.strikethroughStyle: NSUnderlineStyle.single.rawValue]
        case "mark":
            return [.backgroundColor: ctx.configuration.theme.highlightColor]
        default:
            return [.underlineStyle: NSUnderlineStyle.single.rawValue]
        }
    }

    /// `styled` with every part inside `collapsed` cut out.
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

    private static func merged(_ ranges: [NSRange]) -> [NSRange] {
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

    /// A `width` or `height` in points: a bare number, `px`, or a percentage of `whole`.
    private static func dimension(_ value: String?, of whole: CGFloat? = nil) -> CGFloat? {
        guard var text = value?.trimmingCharacters(in: .whitespaces).lowercased() else { return nil }
        var unit: CGFloat = 1
        if text.hasSuffix("%") {
            guard let whole else { return nil }
            unit = whole / 100
            text.removeLast()
        } else if text.hasSuffix("px") {
            text.removeLast(2)
        }
        guard let number = Double(text), number.isFinite, number > 0 else { return nil }
        return min(4096, CGFloat(number) * unit)
    }

    private static func alignedParagraphStyle(_ alignment: NSTextAlignment, ctx: MarkdownStyler.StylingContext) -> NSParagraphStyle {
        let style = NSMutableParagraphStyle()
        style.alignment = alignment
        style.minimumLineHeight = ceil(ctx.baseDefaultLineHeight) + ctx.configuration.paragraph.lineHeightExtraSpacing
        style.paragraphSpacing = ceil(ctx.baseDefaultLineHeight * ctx.configuration.paragraph.spacingFactor)
        style.lineBreakMode = .byWordWrapping
        return style
    }

    /// Gives every paragraph style inside `container` its alignment, splitting one that runs past it.
    private static func realigned(_ styled: [StyledRange], in container: NSRange, to alignment: NSTextAlignment) -> [StyledRange] {
        styled.flatMap { range, attributes -> [StyledRange] in
            let inside = NSIntersectionRange(range, container)
            guard inside.length > 0, let style = attributes[.paragraphStyle] as? NSParagraphStyle,
                  let aligned = style.mutableCopy() as? NSMutableParagraphStyle else { return [(range, attributes)] }
            aligned.alignment = alignment
            var pieces: [StyledRange] = [(inside, attributes.merging([.paragraphStyle: aligned]) { $1 })]
            if range.location < inside.location {
                pieces.insert((NSRange(location: range.location, length: inside.location - range.location), attributes), at: 0)
            }
            if NSMaxRange(inside) < NSMaxRange(range) {
                pieces.append((NSRange(location: NSMaxRange(inside), length: NSMaxRange(range) - NSMaxRange(inside)), attributes))
            }
            return pieces
        }
    }
}
