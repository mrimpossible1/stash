import Foundation

/// How the popover filters history. v1 ships `PlainTextSearch`. Meaning search
/// (Magellan's EmbeddingGemma model) slots in as a second conformer that ranks
/// by embedding similarity; its vectors would be sealed next to the index
/// under their own `DataKey` purpose, never stored in the clear.
public protocol ClipSearch {
    func search(_ query: String, in items: [ClipItem]) -> [ClipItem]
}

/// Every whitespace-separated term must appear (case- and diacritic-insensitive)
/// in the text, file names or source app name. Order is kept.
public struct PlainTextSearch: ClipSearch {
    public init() {}

    public func search(_ query: String, in items: [ClipItem]) -> [ClipItem] {
        let terms = query.split(whereSeparator: \.isWhitespace).map(String.init)
        guard !terms.isEmpty else { return items }
        return items.filter { item in
            let hay = item.text + " " + (item.sourceName ?? "")
            return terms.allSatisfy { hay.range(of: $0, options: [.caseInsensitive, .diacriticInsensitive]) != nil }
        }
    }
}
