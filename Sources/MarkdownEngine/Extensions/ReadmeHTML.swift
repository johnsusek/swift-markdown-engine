import Foundation

struct ReadmeHTML {
  struct Tag {
    let name: String
    let range: NSRange
    let attributes: [String: String]
  }

  struct Pair {
    let open: Tag
    let close: Tag

    var range: NSRange { NSUnionRange(open.range, close.range) }
    var body: NSRange { NSRange(location: NSMaxRange(open.range), length: close.range.location - NSMaxRange(open.range)) }
  }

  struct Image {
    let tag: Tag
    let paragraph: Pair?

    var range: NSRange { paragraph?.range ?? tag.range }
  }

  struct Disclosure {
    let details: Pair
    let summary: Pair?

    var range: NSRange { details.range }
  }

  private static let tags = try! NSRegularExpression(pattern: #"<!--(?:.*?-->|.*\z)|<(/?)([A-Za-z][A-Za-z0-9-]*)(?=[\s/>])((?:"[^"]*"|'[^']*'|[^"'<>])*?)>"#, options: [.dotMatchesLineSeparators])
  private static let attributes = try! NSRegularExpression(
    pattern: #"\s+([A-Za-z_:][A-Za-z0-9_.:-]*)(?:\s*=\s*(?:"([^"]*)"|'([^']*)'|([^\s"'=`<>]+)))?"#
  )
  private static let names: Set<String> = ["details", "summary", "img", "p", "kbd", "sub", "sup", "ins"]

  var spans: [Pair] = []
  var images: [Image] = []
  var disclosures: [Disclosure] = []
  var markers: [NSRange] = []

  init() {}

  init(_ text: NSString, tokens: [MarkdownToken]) {
    guard text.range(of: "<").location != NSNotFound else { return }

    let protected = tokens.filter { token in
      [.inlineCode, .codeBlock, .backslashEscape, .link, .imageLink].contains(token.kind)
    }.map(\.range).sorted { $0.location < $1.location }
    var protectedIndex = 0
    var stack: [Tag] = []
    var paragraphs: [Pair] = []
    var details: [Pair] = []
    var summaries: [Pair] = []
    var imageTags: [Tag] = []
    let source = text as String
    Self.tags.enumerateMatches(in: source, range: NSRange(location: 0, length: text.length)) { match, _, _ in
      guard let match, match.range(at: 2).location != NSNotFound else { return }

      while protectedIndex < protected.count, NSMaxRange(protected[protectedIndex]) <= match.range.location {
        protectedIndex += 1
      }

      if protectedIndex < protected.count, NSLocationInRange(match.range.location, protected[protectedIndex]) { return }

      let name = text.substring(with: match.range(at: 2)).lowercased()
      guard Self.names.contains(name) else { return }

      let closing = match.range(at: 1).length > 0
      let attributeText = text.substring(with: match.range(at: 3))
      let tag = Tag(name: name, range: match.range, attributes: closing ? [:] : Self.parseAttributes(attributeText))
      markers.append(tag.range)

      if !closing {
        if name == "img" {
          if let src = tag.attributes["src"], !src.isEmpty { imageTags.append(tag) }
        } else if !attributeText.hasSuffix("/") {
          stack.append(tag)
        }

        return
      }

      guard let openingIndex = stack.lastIndex(where: { $0.name == name }) else { return }

      let open = stack[openingIndex]
      stack.removeSubrange(openingIndex...)
      let pair = Pair(open: open, close: tag)

      switch name {
      case "p": paragraphs.append(pair)
      case "details": details.append(pair)
      case "summary": summaries.append(pair)
      default:
        if text.paragraphRange(for: open.range).location == text.paragraphRange(for: tag.range).location {
          spans.append(pair)
        }
      }
    }

    images = imageTags.map { tag in
      let paragraph = paragraphs.first { pair in
        pair.body.contains(tag.range) && text.substring(with: pair.body).trimmingCharacters(in: .whitespacesAndNewlines)
          == text.substring(with: tag.range)
      }
      return Image(tag: tag, paragraph: paragraph)
    }
    disclosures = details.map { pair in
      let summary = summaries.first { candidate in
        guard pair.body.contains(candidate.range) else { return false }

        let prefix = NSRange(location: pair.body.location, length: candidate.range.location - pair.body.location)
        return text.substring(with: prefix).trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
      }
      return Disclosure(details: pair, summary: summary)
    }
  }

  private static func parseAttributes(_ source: String) -> [String: String] {
    let text = source as NSString
    var result: [String: String] = [:]

    Self.attributes.enumerateMatches(in: source, range: NSRange(location: 0, length: text.length)) { match, _, _ in
      guard let match else { return }

      let name = text.substring(with: match.range(at: 1)).lowercased()
      let value = (2...4).map(match.range(at:)).first { $0.location != NSNotFound }
      if result[name] == nil { result[name] = value.map(text.substring(with:)) ?? "" }
    }

    return result
  }

  func activeRanges(for selection: NSRange?) -> Set<NSRange> {
    guard let selection else { return [] }

    return Set((spans.map(\.range) + images.map(\.range) + disclosures.map(\.range)).filter { range in
      Self.intersects(selection, range)
    })
  }

  static func intersects(_ selection: NSRange, _ range: NSRange) -> Bool {
    if selection.length == 0 {
      return range.location < selection.location && selection.location < NSMaxRange(range)
    }
    return NSIntersectionRange(selection, range).length > 0
  }

  func collapsedBodies(for selection: NSRange?) -> [NSRange] {
    disclosures.compactMap { disclosure in
      guard let summary = disclosure.summary,
            disclosure.details.open.attributes["open"] == nil,
            selection.map({ !Self.intersects($0, disclosure.range) }) ?? true else { return nil }

      let start = NSMaxRange(summary.close.range)
      return NSRange(location: start, length: NSMaxRange(disclosure.range) - start)
    }
  }

  func matchesMarkers(of previous: ReadmeHTML, after edit: NSRange, delta: Int) -> Bool {
    guard markers.count == previous.markers.count, edit.length - delta >= 0 else { return false }

    let oldEnd = NSMaxRange(edit) - delta
    return zip(previous.markers, markers).allSatisfy { old, new in
      if NSMaxRange(old) <= edit.location { return old == new }
      if old.location < oldEnd { return false }
      return NSRange(location: old.location + delta, length: old.length) == new
    }
  }
}

private extension NSRange {
  func contains(_ other: NSRange) -> Bool {
    location <= other.location && NSMaxRange(other) <= NSMaxRange(self)
  }
}
