//
//  EmojiExtension.swift
//  MarkdownEngine
//
//  `:name:` shortcodes shown as the emoji they name, the way GitHub shows
//  them. Not registered by default; embedders opt in via:
//
//      configuration.extensions = [EmojiExtension(aliases: ["+1": "👍"])]
//
//  The engine ships no alias table: the embedder supplies one (GitHub's
//  gemoji table is the usual choice). A value that starts with `https://` is
//  drawn as an image loaded through `services.images`, as GitHub's own
//  `:shipit:` is. The source keeps the shortcode; the caret inside one shows
//  it again.
//

import Foundation

public struct EmojiExtension: MarkdownExtension, DocumentExtension {

    public static let identifier = "emoji"

    /// Shortcode names without their colons (`"+1"`), each mapped to the
    /// emoji it shows or to the `https://` address of an image.
    public let aliases: [String: String]
    /// Hashed once here: the registry asks on every update pass, and a
    /// gemoji table has some 1,900 entries.
    let settingsFingerprint: String

    public init(aliases: [String: String]) {
        self.aliases = aliases
        settingsFingerprint = String(aliases.hashValue)
    }

    public var id: String { Self.identifier }

    public func contentAttributes(theme: MarkdownEditorTheme) -> [NSAttributedString.Key: Any] { [:] }

    public func html(childrenHTML: String) -> String { childrenHTML }

    func scan(_ text: NSString, tokens: [MarkdownToken], claimed: [NSRange]) -> any DocumentScan {
        EmojiScan(text, tokens: tokens, claimed: claimed, aliases: aliases)
    }
}

/// The shortcodes in one text that name a known emoji.
struct EmojiScan: DocumentScan {
    struct Emoji {
        let range: NSRange
        let value: String
    }

    private static let shortcode = try! NSRegularExpression(pattern: #":([a-zA-Z0-9_+-]+):"#)

    let emojis: [Emoji]

    init(_ text: NSString, tokens: [MarkdownToken], claimed: [NSRange], aliases: [String: String]) {
        guard !aliases.isEmpty, text.range(of: ":").location != NSNotFound else {
            emojis = []
            return
        }
        let protected = ProtectedSource(tokens: tokens, claimed: claimed)
        emojis = Self.shortcode.matches(in: text as String, range: NSRange(location: 0, length: text.length))
            .compactMap { match in
                guard !protected.intersects(match.range),
                      let value = aliases[text.substring(with: match.range(at: 1))] else { return nil }
                return Emoji(range: match.range, value: value)
            }
    }

    var markers: [NSRange] { emojis.map(\.range) }

    var selfContainedMarkers: [NSRange] { markers }

    func activeRanges(for selection: NSRange?) -> Set<NSRange> {
        DocumentScans.ranges(markers, touchedBy: selection)
    }
}
