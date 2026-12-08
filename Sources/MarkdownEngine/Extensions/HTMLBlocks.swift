//
//  HTMLBlocks.swift
//  MarkdownEngine
//
//  HTML lists and tables, built from the elements `HTMLScan` paired. A list
//  becomes numbered or bulleted items with their depth; a table becomes the
//  same model a Markdown table renders from, its cells converted to Markdown.
//

import Foundation

struct HTMLList {
    struct Item {
        let element: HTMLScan.Pair
        let marker: String
        let depth: Int
    }

    let range: NSRange
    /// The `<ul>` and `<ol>` elements, outer one first.
    let containers: [HTMLScan.Pair]
    let items: [Item]

    /// The outermost lists among `elements`, each with its nested lists' items.
    static func roots(in elements: [HTMLScan.Pair], children: [NSRange?: [HTMLScan.Pair]]) -> [Self] {
        let lists = elements.filter { ["ul", "ol"].contains($0.open.name) }
        let listStarts = Set(lists.map(\.open.range))
        let nestedStarts = Set(elements.filter { $0.open.name == "li" && $0.open.parent.map(listStarts.contains) == true }.map(\.open.range))

        return lists.filter { $0.open.parent.map(nestedStarts.contains) != true }.compactMap { root in
            var containers: [HTMLScan.Pair] = []
            var items: [Item] = []

            func collect(_ list: HTMLScan.Pair, depth: Int) {
                containers.append(list)
                let ordered = list.open.name == "ol"
                let reversed = list.open.attributes["reversed"] != nil
                let increment = reversed ? -1 : 1
                let rows = (children[list.open.range] ?? []).filter { $0.open.name == "li" }
                var number = list.open.attributes["start"].flatMap(Int.init) ?? (reversed ? rows.count : 1)
                for row in rows {
                    number = row.open.attributes["value"].flatMap(Int.init) ?? number
                    items.append(Item(element: row, marker: ordered ? "\(number)." : "•", depth: depth))
                    let next = number.addingReportingOverflow(increment)
                    if !next.overflow { number = next.partialValue }
                    for nested in children[row.open.range] ?? [] where listStarts.contains(nested.open.range) {
                        collect(nested, depth: depth + 1)
                    }
                }
            }

            collect(root, depth: 0)
            return items.isEmpty ? nil : Self(range: root.range, containers: containers, items: items)
        }
    }
}

struct HTMLTable {
    let range: NSRange
    let model: MarkdownStyler.ParsedTable

    init?(_ table: HTMLScan.Pair, children: [NSRange?: [HTMLScan.Pair]], text: NSString) {
        let rows = (children[table.open.range] ?? []).flatMap { element -> [HTMLScan.Pair] in
            if element.open.name == "tr" { return [element] }
            if ["thead", "tbody", "tfoot"].contains(element.open.name) {
                return (children[element.open.range] ?? []).filter { $0.open.name == "tr" }
            }
            return []
        }
        let rowsAndCells = rows.map { row in
            (children[row.open.range] ?? []).filter { ["th", "td"].contains($0.open.name) }
        }.filter { !$0.isEmpty }
        guard let first = rowsAndCells.first else { return nil }

        let columnCount = rowsAndCells.map(\.count).max() ?? first.count
        let alignments: [MarkdownStyler.TableAlignment] = (0..<columnCount).map { index in
            let column = rowsAndCells.lazy.compactMap { $0.indices.contains(index) ? $0[index].open.attributes["align"]?.lowercased() : nil }
            switch column.first {
            case "center": return .center
            case "right": return .right
            default: return .left
            }
        }
        let contents = rowsAndCells.map { cells in
            cells.map { HTMLToMarkdownConverter.inlineMarkdown(fromHTML: text.substring(with: $0.body)) }
                + Array(repeating: "", count: columnCount - cells.count)
        }
        range = table.range
        model = MarkdownStyler.ParsedTable(
            header: contents[0], alignments: alignments, rows: Array(contents.dropFirst()),
            hasHeader: first.contains { $0.open.name == "th" }
        )
    }
}
