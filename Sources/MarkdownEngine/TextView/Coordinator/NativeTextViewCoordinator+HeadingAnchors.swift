//
//  NativeTextViewCoordinator+HeadingAnchors.swift
//  MarkdownEngine
//
//  In-document links: `[Install](#install)` scrolls to the heading whose
//  GitHub anchor is `install`, or to an anchor a document extension holds
//  (a footnote's `#fn-1`), when the host leaves the activation to the editor.
//

import AppKit

extension NativeTextViewCoordinator {
    private static let htmlTag = try! NSRegularExpression(pattern: "<[^>]*>")

    /// Moves the caret to the end of what `fragment` names and scrolls it into
    /// view: a document extension's anchor first, then a heading. Returns false
    /// when nothing has that anchor.
    func scrollToAnchor(named fragment: String, in textView: NSTextView) -> Bool {
        let name = fragment.removingPercentEncoding ?? fragment
        let source = textView.string
        let parsed = parsedDocument(for: source)
        guard let target = parsed.documentScans.anchor(named: name)
            ?? heading(anchoredBy: name, in: parsed, text: source as NSString) else { return false }

        DispatchQueue.main.async { [weak textView] in
            guard let textView, textView.string == source else { return }
            textView.setSelectedRange(NSRange(location: NSMaxRange(target), length: 0))
            textView.scrollRangeToVisible(target)
        }
        return true
    }

    /// The heading whose GitHub anchor is `name`: its shown text in lowercase,
    /// punctuation dropped, spaces as hyphens, and a repeated title numbered
    /// from `-1`. Returns the heading's line without its line break.
    func heading(anchoredBy name: String, in parsed: ParsedDocument, text: NSString) -> NSRange? {
        // Syntax inside a heading (emphasis markers, a link's destination) is
        // not part of the title GitHub slugs.
        let syntax = NSMutableIndexSet()
        for token in parsed.tokens where token.kind != .heading {
            var ranges = token.markerRanges
            if token.kind == .link || token.kind == .imageLink {
                let labelEnd = NSMaxRange(token.contentRange)
                ranges.append(NSRange(location: labelEnd, length: NSMaxRange(token.range) - labelEnd))
            }
            ranges.forEach(syntax.add(in:))
        }

        // A document extension's headings (`<h2>Usage</h2>`) are numbered
        // with Markdown's, in document order. A jump to one of them goes to
        // the end of its element, a jump to a Markdown heading to its line.
        var headings = parsed.tokens.filter { $0.kind == .heading }.map { (title: $0.contentRange, range: $0.range, isElement: false) }
        headings += parsed.documentScans.headings.map { ($0.title, $0.range, true) }
        headings.sort { $0.title.location < $1.title.location }

        var seen: [String: Int] = [:]
        for heading in headings {
            let title = heading.title
            let units = (title.location..<NSMaxRange(title)).filter { !syntax.contains($0) }.map(text.character(at:))
            let shown = String(utf16CodeUnits: units, count: units.count)
            let tagless = Self.htmlTag.stringByReplacingMatches(
                in: shown, range: NSRange(location: 0, length: (shown as NSString).length), withTemplate: ""
            )
            let words = HTMLToMarkdownConverter.decodeHTMLEntities(tagless).trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
            let kept = words.unicodeScalars.filter { CharacterSet.alphanumerics.contains($0) || " -_".unicodeScalars.contains($0) }
            let slug = String(String.UnicodeScalarView(kept)).replacingOccurrences(of: " ", with: "-")
            let repeats = seen[slug, default: 0]
            seen[slug] = repeats + 1
            guard name.lowercased() == (repeats == 0 ? slug : "\(slug)-\(repeats)") else { continue }
            if heading.isElement { return heading.range }

            let line = text.lineRange(for: heading.range)
            var end = NSMaxRange(line)
            while end > line.location, CharacterSet.newlines.contains(UnicodeScalar(text.character(at: end - 1)) ?? " ") { end -= 1 }
            return NSRange(location: line.location, length: end - line.location)
        }
        return nil
    }
}

public extension NSTextView {
    /// Scrolls an editor's text view to the heading `fragment` names, as a
    /// `[label](#fragment)` link in the document would, and puts the caret
    /// there. For a host that opens a document at an anchor, such as a link
    /// to `other.md#usage` from another file.
    ///
    /// - Parameter fragment: A GitHub-style heading anchor, without `#`.
    /// - Returns: False when the text view is not a Markdown editor's or no
    ///   heading has that anchor.
    @discardableResult
    func revealMarkdownAnchor(_ fragment: String) -> Bool {
        guard let coordinator = delegate as? NativeTextViewCoordinator else { return false }
        return coordinator.scrollToAnchor(named: fragment, in: self)
    }
}
