//
//  HTMLExtension.swift
//  MarkdownEngine
//
//  The HTML that READMEs use, rendered natively: inline tags (`<kbd>`,
//  `<sup>`, `<mark>`, …), links and named anchors, images and `<picture>`,
//  aligned paragraphs and `<div>`/`<center>` containers, headings,
//  `<details>`, lists, tables, comments and `<br>`. Not registered by
//  default; embedders opt in via:
//
//      configuration.extensions = [HTMLExtension(), AlertExtension(), …]
//
//  List it before the other document extensions: they skip what it claims,
//  so a `:smile:` inside an HTML comment stays a comment. Each tag shows its
//  source while the selection is inside its element; a container shows only
//  its own tags, since it can hold most of a document.
//

import Foundation

public struct HTMLExtension: MarkdownExtension, DocumentExtension {

    public static let identifier = "html"

    public init() {}

    public var id: String { Self.identifier }

    public func contentAttributes(theme: MarkdownEditorTheme) -> [NSAttributedString.Key: Any] { [:] }

    public func html(childrenHTML: String) -> String { childrenHTML }

    func scan(_ text: NSString, tokens: [MarkdownToken], claimed: [NSRange]) -> any DocumentScan {
        HTMLScan(text, tokens: tokens, claimed: claimed)
    }
}

/// The HTML elements in one text.
struct HTMLScan: DocumentScan {
    struct Tag {
        let name: String
        let range: NSRange
        let attributes: [String: String]
        /// The open tag of the element this one sits in.
        let parent: NSRange?
    }

    /// An element: its open tag and its close tag.
    struct Pair {
        let open: Tag
        let close: Tag

        var headingLevel: Int? { HTMLScan.headingLevels[open.name] }
        var alignment: String? { open.name == "center" ? "center" : open.attributes["align"] }
        var isBlock: Bool { headingLevel != nil || open.name == "p" }
        var range: NSRange { NSUnionRange(open.range, close.range) }
        var body: NSRange { NSRange(location: NSMaxRange(open.range), length: close.range.location - NSMaxRange(open.range)) }
    }

    struct Image {
        let tag: Tag
        /// The `<p>`, `<div>` or `<center>` that holds nothing but this image.
        let paragraph: Pair?
        /// The `<a>` that holds nothing but this image.
        let link: Pair?
        let picture: Pair?
        let sources: [Tag]
        /// The outermost of those elements, with any `<br>` that ends its line.
        let range: NSRange

        /// The `<picture>` source for the appearance, or the `<img>` source.
        func source(dark: Bool) -> String? {
            for source in sources {
                let media = source.attributes["media"]?.lowercased().filter { !$0.isWhitespace }
                if let media, media != (dark ? "(prefers-color-scheme:dark)" : "(prefers-color-scheme:light)") { continue }
                if let set = source.attributes["srcset"],
                   let candidate = set.split(separator: ",").first?.split(whereSeparator: \.isWhitespace).first {
                    return String(candidate)
                }
            }
            return tag.attributes["src"]
        }
    }

    struct Disclosure {
        let details: Pair
        let summary: Pair?

        var range: NSRange { details.range }
    }

    private static let tags = try! NSRegularExpression(
        pattern: #"<!--(?:.*?-->|.*\z)|<(/?)([A-Za-z][A-Za-z0-9-]*)(?=[\s/>])((?:"[^"]*"|'[^']*'|[^"'<>])*?)>"#,
        options: [.dotMatchesLineSeparators]
    )
    private static let attributes = try! NSRegularExpression(
        pattern: #"\s+([A-Za-z_:][A-Za-z0-9_.:-]*)(?:\s*=\s*(?:"([^"]*)"|'([^']*)'|([^\s"'=`<>]+)))?"#
    )
    static let headingLevels = Dictionary(uniqueKeysWithValues: (1...6).map { ("h\($0)", $0) })
    private static let structuralNames: Set<String> = [
        "ul", "ol", "li", "table", "caption", "thead", "tbody", "tfoot", "tr", "th", "td", "picture",
    ]
    /// Elements whose content is not HTML: everything up to the close tag is theirs.
    private static let opaqueNames: Set<String> = [
        "script", "style", "iframe", "title", "textarea", "xmp", "noembed", "noframes", "plaintext", "pre",
    ]
    private static let voidNames: Set<String> = ["img", "br", "source"]
    private static let names = Set([
        "details", "summary", "img", "p", "kbd", "code", "sub", "sup", "ins", "u",
        "b", "strong", "i", "em", "s", "strike", "del", "mark", "small", "a", "div", "center",
    ]).union(headingLevels.keys).union(structuralNames).union(opaqueNames).union(voidNames)

    /// Headings, paragraphs and inline elements, outer ones first.
    private(set) var textElements: [Pair] = []
    /// `<div>` and `<center>`, which only lay out what they hold. Outer ones come first.
    private(set) var containers: [Pair] = []
    /// Every `<p>`, `<div>` and `<center>` that aligns what it holds. Outer ones come first.
    private(set) var aligned: [Pair] = []
    /// What a `#name` link reaches: elements by `id`, and `<a name>`.
    private(set) var named: [String: NSRange] = [:]
    private(set) var images: [Image] = []
    private(set) var disclosures: [Disclosure] = []
    private(set) var comments: [NSRange] = []
    private(set) var breaks: [NSRange] = []
    private(set) var lists: [HTMLList] = []
    private(set) var tables: [HTMLTable] = []
    private(set) var markers: [NSRange] = []
    private(set) var claimed: [NSRange] = []

    init(_ text: NSString, tokens: [MarkdownToken], claimed earlier: [NSRange]) {
        guard text.range(of: "<").location != NSNotFound else { return }
        let protected = ProtectedSource(tokens: tokens, claimed: earlier)
        var stack: [Tag] = []
        var paragraphs: [Pair] = []
        var details: [Pair] = []
        var summaries: [Pair] = []
        var links: [Pair] = []
        var opaqueRanges: [NSRange] = []
        var structures: [Pair] = []
        var imageTags: [Tag] = []
        var sourceTags: [Tag] = []
        var cursor = 0
        let source = text as String

        while cursor < text.length, let match = Self.tags.firstMatch(
            in: source, range: NSRange(location: cursor, length: text.length - cursor)
        ) {
            cursor = NSMaxRange(match.range)
            if let skipped = protected.range(containing: match.range.location) {
                cursor = NSMaxRange(skipped)
                continue
            }

            if let opaque = stack.last, Self.opaqueNames.contains(opaque.name) {
                if match.range(at: 2).location != NSNotFound, match.range(at: 1).length > 0,
                   text.substring(with: match.range(at: 2)).lowercased() == opaque.name {
                    opaqueRanges.append(NSUnionRange(opaque.range, match.range))
                    stack.removeLast()
                } else if match.range(at: 2).location == NSNotFound {
                    // A comment inside opaque content is text; look again just past `<!--`.
                    cursor = match.range.location + 4
                }
                continue
            }

            if match.range(at: 2).location == NSNotFound {
                comments.append(match.range)
                markers.append(match.range)
                continue
            }

            let name = text.substring(with: match.range(at: 2)).lowercased()
            guard Self.names.contains(name) else { continue }
            let closing = match.range(at: 1).length > 0
            let impliedEnd = Tag(name: "li", range: NSRange(location: match.range.location, length: 0), attributes: [:], parent: nil)

            // An `<li>` may leave out its end tag: it ends where the next item starts or where its list ends.
            if !closing, name == "li", let item = stack.lastIndex(where: { $0.name == "li" }),
               item > stack.lastIndex(where: { ["ul", "ol"].contains($0.name) }) ?? -1 {
                structures.append(Pair(open: stack[item], close: impliedEnd))
                stack.removeSubrange(item...)
            }

            let attributeText = text.substring(with: match.range(at: 3))
            let tag = Tag(
                name: name, range: match.range,
                attributes: closing ? [:] : Self.parseAttributes(attributeText), parent: stack.last?.range
            )
            markers.append(tag.range)

            if !closing {
                switch name {
                case "img":
                    if let src = tag.attributes["src"], !src.isEmpty { imageTags.append(tag) }
                    if let id = tag.attributes["id"], named[id] == nil { named[id] = tag.range }
                case "source":
                    sourceTags.append(tag)
                case "br":
                    breaks.append(tag.range)
                default:
                    if !attributeText.hasSuffix("/") { stack.append(tag) }
                }
                continue
            }

            guard let openingIndex = stack.lastIndex(where: { $0.name == name }) else { continue }
            let open = stack[openingIndex]
            if ["ul", "ol"].contains(name) {
                structures += stack[(openingIndex + 1)...].filter { $0.name == "li" }.map { Pair(open: $0, close: impliedEnd) }
            }
            stack.removeSubrange(openingIndex...)
            let pair = Pair(open: open, close: tag)
            for key in [open.attributes["id"], name == "a" ? open.attributes["name"] : nil] {
                if let key, !key.isEmpty, named[key] == nil { named[key] = pair.range }
            }

            switch name {
            case "p": paragraphs.append(pair)
            case "div", "center": containers.append(pair)
            case "details": details.append(pair)
            case "summary": summaries.append(pair)
            case _ where Self.structuralNames.contains(name): structures.append(pair)
            default:
                if name == "a" { links.append(pair) }
                // An inline element that spans paragraphs is malformed for
                // Markdown; leave it as text.
                if pair.isBlock || text.paragraphRange(for: open.range).location == text.paragraphRange(for: tag.range).location {
                    textElements.append(pair)
                }
            }
        }

        func holdsOnly(_ range: NSRange, _ pair: Pair) -> Bool {
            pair.body.encloses(range) && text.substring(with: pair.body).trimmingCharacters(in: .whitespacesAndNewlines)
                == text.substring(with: range)
        }

        let children = Dictionary(grouping: structures, by: \.open.parent)
        // A table inside a cell belongs to that cell's text, not to a block of its own.
        let tablePairs = structures.filter { $0.open.name == "table" }
        tables = tablePairs.filter { table in !tablePairs.contains { $0.range != table.range && $0.range.encloses(table.range) } }
            .compactMap { HTMLTable($0, children: children, text: text) }
        // What a table holds draws in its cells. Styled as an element of its
        // own too, an image or a `<br>` in a cell would draw a second time,
        // on the table's collapsed source.
        let tableRanges = tables.map(\.range)
        func inTable(_ range: NSRange) -> Bool {
            var lower = 0
            var upper = tableRanges.count
            while lower < upper {
                let middle = (lower + upper) / 2
                if tableRanges[middle].location <= range.location { lower = middle + 1 } else { upper = middle }
            }
            return lower > 0 && tableRanges[lower - 1].encloses(range)
        }
        if !tables.isEmpty {
            imageTags.removeAll { inTable($0.range) }
            comments.removeAll(where: inTable)
            breaks.removeAll(where: inTable)
            paragraphs.removeAll { inTable($0.range) }
            containers.removeAll { inTable($0.range) }
            details.removeAll { inTable($0.range) }
            textElements.removeAll { inTable($0.range) }
        }
        lists = HTMLList.roots(in: structures, children: children).filter { !inTable($0.range) }

        let pictures = structures.filter { $0.open.name == "picture" }
        let breakEnds = Dictionary(breaks.map { ($0.location, NSMaxRange($0)) }, uniquingKeysWith: { first, _ in first })
        var joinedBreaks: Set<Int> = []
        images = imageTags.map { tag in
            let picture = pictures.first { $0.open.range == tag.parent }
            let imageRange = picture?.range ?? tag.range
            let link = links.first { holdsOnly(imageRange, $0) }
            let paragraph = (paragraphs + containers).first { holdsOnly(link?.range ?? imageRange, $0) }
            let sources = picture.map { pair in sourceTags.filter { $0.parent == pair.open.range } } ?? []
            let outer = paragraph?.range ?? link?.range ?? imageRange

            // A `<br>` that ends the image's line adds nothing to it, since
            // the line ends there anyway. It joins the image, which then
            // still counts as alone on its line.
            var end = NSMaxRange(outer)
            var starts: [Int] = []
            while let next = breakEnds[Self.skippingBlanks(from: end, in: text)] {
                starts.append(Self.skippingBlanks(from: end, in: text))
                end = next
            }
            if starts.isEmpty || !Self.endsLine(end, in: text) { end = NSMaxRange(outer) } else { joinedBreaks.formUnion(starts) }
            return Image(
                tag: tag, paragraph: paragraph, link: link, picture: picture, sources: sources,
                range: NSRange(location: outer.location, length: end - outer.location)
            )
        }
        breaks.removeAll { joinedBreaks.contains($0.location) }
        // The image carries its link itself, so it can still stand as a block.
        let imageLinks = Set(images.compactMap { $0.link?.range })
        textElements.removeAll { imageLinks.contains($0.range) }
        // A name on any element of an image is a name for the whole image.
        var imageRanges: [NSRange: NSRange] = [:]
        for image in images {
            for inner in [image.tag.range, image.picture?.range, image.link?.range, image.paragraph?.range] {
                if let inner { imageRanges[inner] = image.range }
            }
        }
        named = named.mapValues { imageRanges[$0] ?? $0 }

        let imageParagraphs = Set(images.compactMap { $0.paragraph?.range })
        aligned = (paragraphs + containers).filter { $0.alignment != nil }.sorted { $0.range.location < $1.range.location }
        textElements += paragraphs.filter { !imageParagraphs.contains($0.range) }
        textElements.sort { $0.range.location < $1.range.location }
        containers.removeAll { imageParagraphs.contains($0.range) }
        containers.sort { $0.range.location < $1.range.location }
        disclosures = details.map { pair in
            let summary = summaries.first { candidate in
                guard pair.body.encloses(candidate.range) else { return false }
                let prefix = NSRange(location: pair.body.location, length: candidate.range.location - pair.body.location)
                return text.substring(with: prefix).trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            }
            return Disclosure(details: pair, summary: summary)
        }

        if let open = stack.last, Self.opaqueNames.contains(open.name) {
            opaqueRanges.append(NSRange(location: open.range.location, length: text.length - open.range.location))
        }
        markers.sort { $0.location < $1.location }
        claimed = markers + opaqueRanges + textElements.filter { $0.open.name == "code" }.map(\.body) + tables.map(\.range)
    }

    private static func parseAttributes(_ source: String) -> [String: String] {
        let text = source as NSString
        var result: [String: String] = [:]
        attributes.enumerateMatches(in: source, range: NSRange(location: 0, length: text.length)) { match, _, _ in
            guard let match else { return }
            let name = text.substring(with: match.range(at: 1)).lowercased()
            let value = (2...4).map(match.range(at:)).first { $0.location != NSNotFound }
            if result[name] == nil {
                result[name] = value.map { HTMLToMarkdownConverter.decodeHTMLEntities(text.substring(with: $0)) } ?? ""
            }
        }
        return result
    }

    /// The first index at or after `location` that holds neither a space nor a tab.
    private static func skippingBlanks(from location: Int, in text: NSString) -> Int {
        var index = location
        while index < text.length, [0x20, 0x09].contains(text.character(at: index)) { index += 1 }
        return index
    }

    /// Whether only blanks lie between `location` and the end of its line.
    static func endsLine(_ location: Int, in text: NSString) -> Bool {
        let index = skippingBlanks(from: location, in: text)
        return index == text.length || [0x0A, 0x0D, 0x2029].contains(text.character(at: index))
    }

    /// The `align` that the innermost `<p>`, `<div>` or `<center>` around `range` gives it.
    func alignment(at range: NSRange) -> String? {
        aligned.last { $0.body.encloses(range) }?.alignment
    }

    var selfContainedMarkers: [NSRange] { comments }

    /// HTML headings, which share `#anchor` slugs with Markdown's.
    var headings: [DocumentHeading] {
        textElements.filter { $0.headingLevel != nil }.map { DocumentHeading(range: $0.range, title: $0.body) }
    }

    /// The `<a>` element at `location`, or the one around the image there.
    func link(at location: Int) -> NSRange? {
        if let image = images.first(where: { $0.link != nil && NSLocationInRange(location, $0.range) }) { return image.link?.range }
        return textElements.last { $0.open.name == "a" && NSLocationInRange(location, $0.range) }?.range
    }

    func activeRanges(for selection: NSRange?) -> Set<NSRange> {
        // A container can hold most of a document, so only its own tags reveal it.
        let spans = textElements.map(\.range) + images.map(\.range) + disclosures.map(\.range)
            + containers.flatMap { [$0.open.range, $0.close.range] }
        let blocks = lists.map(\.range) + tables.map(\.range)
        return DocumentScans.ranges(spans + blocks + comments + breaks, touchedBy: selection)
    }

    /// The bodies of closed `<details>` the selection is not in. A read-only
    /// editor has no selection that could open one, so there none is closed.
    func collapsedRanges(for selection: NSRange?) -> [NSRange] {
        guard let selection else { return [] }
        return disclosures.compactMap { disclosure in
            guard let summary = disclosure.summary,
                  disclosure.details.open.attributes["open"] == nil,
                  !DocumentScans.selection(selection, touches: disclosure.range) else { return nil }
            let start = NSMaxRange(summary.close.range)
            return NSRange(location: start, length: NSMaxRange(disclosure.range) - start)
        }
    }

    /// An element with that `id`, or an `<a name>`.
    func anchor(named name: String) -> NSRange? { named[name] }

    func suppressesSpelling(in range: NSRange) -> Bool {
        images.contains { NSIntersectionRange($0.range, range).length > 0 }
    }

    func widthDependentParagraphs(in text: NSString) -> [NSRange] {
        (images.map(\.range) + tables.map(\.range)).map { text.paragraphRange(for: $0) }
    }

    func appearanceDependentParagraphs(in text: NSString) -> [NSRange] {
        images.compactMap { image in image.picture.map { text.paragraphRange(for: $0.range) } }
    }
}

extension NSRange {
    fileprivate func encloses(_ other: NSRange) -> Bool {
        location <= other.location && NSMaxRange(other) <= NSMaxRange(self)
    }
}
