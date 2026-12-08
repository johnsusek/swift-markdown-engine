//
//  FootnoteExtension.swift
//  MarkdownEngine
//
//  GitHub footnotes: a reference `[^label]` shows as a superscript number and
//  its definition `[^label]:` as that number, numbered by first reference.
//  Not registered by default; embedders opt in via:
//
//      configuration.extensions = [FootnoteExtension()]
//
//  A reference links to `#fn-N` and a definition back to `#fnref-N`, the
//  anchors GitHub gives them, so a click jumps either way unless the host
//  takes the activation. A reference without a definition stays literal.
//

import Foundation

public struct FootnoteExtension: MarkdownExtension, DocumentExtension {

    public static let identifier = "footnote"

    public init() {}

    public var id: String { Self.identifier }

    public func contentAttributes(theme: MarkdownEditorTheme) -> [NSAttributedString.Key: Any] { [:] }

    public func html(childrenHTML: String) -> String { childrenHTML }

    func scan(_ text: NSString, tokens: [MarkdownToken], claimed: [NSRange]) -> any DocumentScan {
        FootnoteScan(text, tokens: tokens, claimed: claimed)
    }
}

/// The footnote references and definitions in one text.
struct FootnoteScan: DocumentScan {
    struct Footnote {
        let label: String
        let number: Int
        let marker: NSRange
        let isDefinition: Bool

        /// The anchor this marker links to: a reference's definition, or a
        /// definition's first reference.
        var destination: String { isDefinition ? "#fnref-\(number)" : "#fn-\(number)" }
    }

    private static let definition = try! NSRegularExpression(pattern: #"^[ \t]{0,3}(\[\^([^\[\]\r\n]+)\]:)"#, options: .anchorsMatchLines)
    private static let reference = try! NSRegularExpression(pattern: #"\[\^([^\[\]\r\n]+)\]"#)

    /// Definitions first appear in reference order; references follow theirs.
    let footnotes: [Footnote]

    init(_ text: NSString, tokens: [MarkdownToken], claimed: [NSRange]) {
        guard text.range(of: "[^").location != NSNotFound else {
            footnotes = []
            return
        }
        let protected = ProtectedSource(tokens: tokens, claimed: claimed)
        let source = text as String
        let whole = NSRange(location: 0, length: text.length)
        func label(_ name: String) -> String { name.split(whereSeparator: \.isWhitespace).joined(separator: " ").lowercased() }

        var definitions: [String: NSRange] = [:]
        var definitionStarts: Set<Int> = []
        for match in Self.definition.matches(in: source, range: whole) where !protected.intersects(match.range) {
            let marker = match.range(at: 1)
            definitionStarts.insert(marker.location)
            let name = label(text.substring(with: match.range(at: 2)))
            if definitions[name] == nil { definitions[name] = marker }
        }

        var numbers: [String: Int] = [:]
        var footnotes: [Footnote] = []
        for match in Self.reference.matches(in: source, range: whole)
        where !protected.intersects(match.range) && !definitionStarts.contains(match.range.location) {
            let name = label(text.substring(with: match.range(at: 1)))
            guard !name.isEmpty, let definition = definitions[name] else { continue }
            let number = numbers[name] ?? numbers.count + 1
            if numbers[name] == nil {
                numbers[name] = number
                footnotes.append(Footnote(label: name, number: number, marker: definition, isDefinition: true))
            }
            footnotes.append(Footnote(label: name, number: number, marker: match.range, isDefinition: false))
        }
        self.footnotes = footnotes
    }

    var markers: [NSRange] { footnotes.map(\.marker) }

    func activeRanges(for selection: NSRange?) -> Set<NSRange> {
        DocumentScans.ranges(markers, touchedBy: selection)
    }

    func link(at location: Int) -> NSRange? {
        footnotes.first { NSLocationInRange(location, $0.marker) }?.marker
    }

    /// `fn-N` is footnote N's definition and `fnref-N` its first reference.
    func anchor(named name: String) -> NSRange? {
        if name.hasPrefix("fnref-"), let number = Int(name.dropFirst(6)) {
            return footnotes.first { !$0.isDefinition && $0.number == number }?.marker
        }
        if name.hasPrefix("fn-"), let number = Int(name.dropFirst(3)) {
            return footnotes.first { $0.isDefinition && $0.number == number }?.marker
        }
        return nil
    }
}
