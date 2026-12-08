//
//  DocumentExtension.swift
//  MarkdownEngine
//
//  The second extension seam, for constructs a delimiter pair cannot hold:
//  ones with attributes, ones that span lines, ones whose shown text differs
//  from their source (`:+1:` shows 👍), and ones that draw. A document
//  extension scans the whole text once per parse and answers questions about
//  what it found. How its constructs look lives apart, in
//  `MarkdownStyler+DocumentExtensions.swift` and the files beside it, so the
//  scans here need Foundation only.
//
//  It keeps the first seam's contract: opt-in through
//  `MarkdownEditorConfiguration.extensions`, the source text never changes,
//  and a construct shows its source while the selection is inside it.
//

import Foundation

/// A `MarkdownExtension` that finds its own constructs across the document.
protocol DocumentExtension: MarkdownExtension {
    /// Runs once per parse, in registration order. `claimed` is what earlier
    /// document extensions matched; this one leaves it alone.
    func scan(_ text: NSString, tokens: [MarkdownToken], claimed: [NSRange]) -> any DocumentScan
    /// What the extension was built with (an alias table, a palette), so an
    /// editor that is handed a new instance knows to scan and style again.
    /// Empty for an extension without settings.
    var settingsFingerprint: String { get }
}

extension DocumentExtension {
    var settingsFingerprint: String { "" }
}

/// One extension's constructs in one parse.
protocol DocumentScan {
    /// Ranges whose count and order define the structure. An edit that changes
    /// them restyles the whole document; any other edit stays incremental.
    var markers: [NSRange] { get }
    /// The markers whose inside matters to nothing but themselves (an emoji's
    /// name). Typing inside one of these stays incremental.
    var selfContainedMarkers: [NSRange] { get }
    /// Source that later document extensions leave alone.
    var claimed: [NSRange] { get }
    /// Constructs that show their source while `selection` is inside them.
    func activeRanges(for selection: NSRange?) -> Set<NSRange>
    /// Where an in-document link to `#name` goes, if this scan holds it.
    func anchor(named name: String) -> NSRange?
    /// The whole source of the link this scan draws at `location`.
    func link(at location: Int) -> NSRange?
    /// Headings this scan draws. They take part in `#anchor` slugs along
    /// with Markdown's, in document order.
    var headings: [DocumentHeading] { get }
    /// Source hidden behind a closed construct, which a width change skips.
    /// `selection` is nil in a read-only editor.
    func collapsedRanges(for selection: NSRange?) -> [NSRange]
    /// Whether spelling marks stay off `range`.
    func suppressesSpelling(in range: NSRange) -> Bool
    /// Paragraphs to restyle when the column width changes.
    func widthDependentParagraphs(in text: NSString) -> [NSRange]
    /// Paragraphs to restyle when the appearance changes.
    func appearanceDependentParagraphs(in text: NSString) -> [NSRange]
}

extension DocumentScan {
    var selfContainedMarkers: [NSRange] { [] }
    var claimed: [NSRange] { [] }
    func anchor(named name: String) -> NSRange? { nil }
    func link(at location: Int) -> NSRange? { nil }
    var headings: [DocumentHeading] { [] }
    func collapsedRanges(for selection: NSRange?) -> [NSRange] { [] }
    func suppressesSpelling(in range: NSRange) -> Bool { false }
    func widthDependentParagraphs(in text: NSString) -> [NSRange] { [] }
    func appearanceDependentParagraphs(in text: NSString) -> [NSRange] { [] }
}

/// A heading a document extension draws.
struct DocumentHeading {
    /// The whole element, which a jump to the heading selects the end of.
    let range: NSRange
    /// The text its anchor is made from.
    let title: NSRange
}

extension MarkdownEditorConfiguration {
    var documentExtensions: [any DocumentExtension] {
        extensions.compactMap { $0 as? any DocumentExtension }
    }
}

/// Every registered document extension's scan of one text.
struct DocumentScans {
    let scans: [any DocumentScan]
    /// All scans' markers, in document order.
    let markers: [NSRange]
    /// Where each self-contained marker starts.
    let selfContained: Set<Int>
    /// The text that was scanned.
    let text: NSString

    init() {
        scans = []
        markers = []
        selfContained = []
        text = ""
    }

    init(_ text: NSString, tokens: [MarkdownToken], extensions: [any DocumentExtension]) {
        var claimed: [NSRange] = []
        var scans: [any DocumentScan] = []
        for documentExtension in extensions {
            let scan = documentExtension.scan(text, tokens: tokens, claimed: claimed)
            claimed += scan.claimed
            scans.append(scan)
        }
        self.scans = scans
        self.text = text
        markers = scans.flatMap(\.markers).sorted { $0.location < $1.location }
        selfContained = Set(scans.flatMap(\.selfContainedMarkers).map(\.location))
    }

    func activeRanges(for selection: NSRange?) -> Set<NSRange> {
        scans.reduce(into: []) { $0.formUnion($1.activeRanges(for: selection)) }
    }

    func anchor(named name: String) -> NSRange? {
        scans.lazy.compactMap { $0.anchor(named: name) }.first
    }

    func link(at location: Int) -> NSRange? {
        scans.lazy.compactMap { $0.link(at: location) }.first
    }

    var headings: [DocumentHeading] { scans.flatMap(\.headings) }

    func collapsedRanges(for selection: NSRange?) -> [NSRange] { scans.flatMap { $0.collapsedRanges(for: selection) } }

    func suppressesSpelling(in range: NSRange) -> Bool { scans.contains { $0.suppressesSpelling(in: range) } }

    func widthDependentParagraphs(in text: NSString) -> [NSRange] { scans.flatMap { $0.widthDependentParagraphs(in: text) } }

    func appearanceDependentParagraphs(in text: NSString) -> [NSRange] { scans.flatMap { $0.appearanceDependentParagraphs(in: text) } }

    /// Whether `edit` left every marker in place, shifted by `delta` past the
    /// edit. When it did, the edit cannot have changed any construct's extent.
    /// An edit inside a self-contained marker may also resize that marker.
    func matchesMarkers(of previous: DocumentScans, after edit: NSRange, delta: Int) -> Bool {
        guard markers.count == previous.markers.count, edit.length - delta >= 0 else { return false }
        let oldEnd = NSMaxRange(edit) - delta
        return zip(previous.markers, markers).allSatisfy { old, new in
            if NSMaxRange(old) <= edit.location { return old == new }
            if old.location >= oldEnd { return NSRange(location: old.location + delta, length: old.length) == new }
            return old.location < edit.location && oldEnd < NSMaxRange(old)
                && previous.selfContained.contains(old.location) && selfContained.contains(new.location)
                && NSRange(location: old.location, length: old.length + delta) == new
        }
    }

    /// The same question when the edit was not tracked (several changes in
    /// one pass, an input method's commit): the edit is then the span in
    /// which this text and `previous`'s differ.
    func matchesMarkers(of previous: DocumentScans) -> Bool {
        var old = [unichar](repeating: 0, count: previous.text.length)
        var new = [unichar](repeating: 0, count: text.length)
        previous.text.getCharacters(&old, range: NSRange(location: 0, length: old.count))
        text.getCharacters(&new, range: NSRange(location: 0, length: new.count))
        let shared = min(old.count, new.count)
        var prefix = 0
        while prefix < shared, old[prefix] == new[prefix] { prefix += 1 }
        var suffix = 0
        while suffix < shared - prefix, old[old.count - 1 - suffix] == new[new.count - 1 - suffix] { suffix += 1 }
        let edit = NSRange(location: prefix, length: new.count - prefix - suffix)
        return matchesMarkers(of: previous, after: edit, delta: new.count - old.count)
    }

    /// Whether `selection` is inside `range`. A caret has to sit strictly
    /// inside, so one at either edge leaves the construct closed.
    static func selection(_ selection: NSRange, touches range: NSRange) -> Bool {
        if selection.length == 0 {
            return range.location < selection.location && selection.location < NSMaxRange(range)
        }
        return NSIntersectionRange(selection, range).length > 0
    }

    /// The members of `ranges` that `selection` is inside.
    static func ranges(_ ranges: [NSRange], touchedBy selection: NSRange?) -> Set<NSRange> {
        guard let selection else { return [] }
        return Set(ranges.filter { Self.selection(selection, touches: $0) })
    }
}

/// Source a document extension never reads as its own syntax: code, formulas,
/// escapes, Markdown images and tables (a table draws its own cells from its
/// source), link destinations, and what earlier document extensions claimed.
struct ProtectedSource {
    /// Sorted by location, none overlapping.
    let ranges: [NSRange]

    init(tokens: [MarkdownToken], claimed: [NSRange]) {
        let fromTokens = tokens.compactMap { token -> NSRange? in
            switch token.kind {
            case .codeBlock, .inlineCode, .inlineLatex, .blockLatex, .backslashEscape, .imageLink, .table:
                return token.range
            case .link:
                let start = NSMaxRange(token.contentRange)
                return NSRange(location: start, length: NSMaxRange(token.range) - start)
            default:
                return nil
            }
        }
        var merged: [NSRange] = []
        for range in (fromTokens + claimed).sorted(by: { $0.location < $1.location }) where range.length > 0 {
            if let last = merged.last, NSMaxRange(last) >= range.location {
                merged[merged.count - 1] = NSUnionRange(last, range)
            } else {
                merged.append(range)
            }
        }
        ranges = merged
    }

    /// The first protected range that ends after `location`.
    private func firstEnding(after location: Int) -> Int {
        var lower = 0
        var upper = ranges.count
        while lower < upper {
            let middle = (lower + upper) / 2
            if NSMaxRange(ranges[middle]) <= location { lower = middle + 1 } else { upper = middle }
        }
        return lower
    }

    func intersects(_ range: NSRange) -> Bool {
        let index = firstEnding(after: range.location)
        return index < ranges.count && NSIntersectionRange(ranges[index], range).length > 0
    }

    /// The protected range that holds `location`, if any.
    func range(containing location: Int) -> NSRange? {
        let index = firstEnding(after: location)
        guard index < ranges.count, NSLocationInRange(location, ranges[index]) else { return nil }
        return ranges[index]
    }
}
