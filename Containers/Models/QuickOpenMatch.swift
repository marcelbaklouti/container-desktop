import Foundation

/// How well a name fits what was typed. Every word has to be in it; the start of a name counts most, then the start of a word in it.
nonisolated enum QuickOpenMatch {
    static func score(_ query: String, title: String, detail: String) -> Int? {
        let words = query.split(whereSeparator: \.isWhitespace)
        guard !words.isEmpty else { return 0 }
        var total = 0
        for word in words {
            if let range = title.range(of: word, options: [.caseInsensitive, .diacriticInsensitive]) {
                let isAtStart = range.lowerBound == title.startIndex
                let isAtWord = isAtStart || !title[title.index(before: range.lowerBound)].isLetter
                total += isAtStart ? 3 : isAtWord ? 2 : 1
            } else if detail.range(of: word, options: [.caseInsensitive, .diacriticInsensitive]) == nil {
                return nil
            }
        }
        return total
    }
}
