import Foundation
import CoreText

struct Entry: Decodable, Equatable {
    let emoji: String
    let name: String
    let keywords: [String]
    let category: Int
}

struct Group {
    // 0 is Recents, 1...9 are catalog groups. A search has no active category.
    let category: Int?
    let entries: [Entry]

    static let titles = [
        "Recents", "Smileys & Emotion", "People & Body", "Animals & Nature",
        "Food & Drink", "Travel & Places", "Activities", "Objects", "Symbols", "Flags"
    ]
    var title: String { category.map { Self.titles[$0] } ?? "Results" }
}

struct Catalog {
    enum LoadError: Error { case empty }
    let groups: [Group]
    private let byEmoji: [String: Entry]
    private let searchIndex: [(entry: Entry, name: String, french: String, terms: String)]

    static func load() throws -> Self {
        let url: URL
        if Bundle.main.bundleURL.pathExtension == "app" {
            guard let resource = Bundle.main.url(forResource: "catalog", withExtension: "json")
            else { throw CocoaError(.fileNoSuchFile) }
            url = resource
        } else {
            // Unbundled SwiftPM runs and tests use the source tree.
            url = URL(fileURLWithPath: "Resources/catalog.json")
        }
        let entries = try JSONDecoder().decode([Entry].self, from: Data(contentsOf: url))
        let font = CTFontCreateWithName("AppleColorEmoji" as CFString, 30, nil)
        let supported = entries.filter { entry in
            // A newer Unicode sequence may render as several glyphs or a fallback box.
            let line = CTLineCreateWithAttributedString(NSAttributedString(
                string: entry.emoji, attributes: [NSAttributedString.Key(kCTFontAttributeName as String): font]
            ))
            guard CTLineGetGlyphCount(line) == 1,
                  let run = (CTLineGetGlyphRuns(line) as! [CTRun]).first,
                  let face = (CTRunGetAttributes(run) as NSDictionary)[kCTFontAttributeName] else { return false }
            return CTFontCopyPostScriptName(face as! CTFont) as String == "AppleColorEmoji"
        }
        guard !supported.isEmpty else { throw LoadError.empty }
        return Catalog(entries: supported)
    }

    init(entries: [Entry]) {
        byEmoji = Dictionary(uniqueKeysWithValues: entries.map { ($0.emoji, $0) })
        groups = (1..<Group.titles.count).compactMap { id in
            let items = entries.filter { $0.category == id - 1 }
            return items.isEmpty ? nil : Group(category: id, entries: items)
        }
        searchIndex = entries.map { item in
            let name = Self.normalize(item.name)
            let keywords = Self.normalize(item.keywords.joined(separator: " "))
            return (item, name, Self.normalize(item.keywords.first ?? ""), " " + name + " " + keywords + " ")
        }
    }

    static func normalize(_ text: String) -> String {
        text.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: Locale(identifier: "en_US_POSIX"))
            .replacingOccurrences(of: "œ", with: "oe")
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private static let favorites = [
        "heart": "❤️", "coeur": "❤️", "love": "❤️", "amour": "❤️", "lol": "😂",
        "mdr": "😂", "rire": "😂", "laugh": "😂", "smile": "😊", "sourire": "😊",
        "ok": "👌", "merci": "🙏", "thanks": "🙏", "yes": "👍", "oui": "👍",
        "party": "🎉", "fete": "🎉", "check": "✅", "fire": "🔥", "feu": "🔥"
    ]

    func sections(query: String, recents: [String]) -> [Group] {
        let query = Self.normalize(query)
        if query.isEmpty {
            let recent = recents.compactMap { byEmoji[$0] }
            return recent.isEmpty ? groups : [Group(category: 0, entries: recent)] + groups
        }
        let preferred = Self.favorites[query]
        let words = query.split(whereSeparator: \.isWhitespace).map { " " + $0 }
        var ranked = [[Entry]](repeating: [], count: 4)
        for (entry, name, french, terms) in searchIndex {
            if entry.emoji == query || entry.emoji == preferred || name == query || french == query {
                ranked[0].append(entry)
            } else if name.hasPrefix(query) || french.hasPrefix(query) {
                ranked[1].append(entry)
            } else if terms.contains(" " + query + " ") {
                ranked[2].append(entry)
            } else if words.allSatisfy({ terms.contains($0) }) {
                ranked[3].append(entry)
            }
        }
        let results = ranked.flatMap { $0 }
        return results.isEmpty ? [] : [Group(category: nil, entries: results)]
    }
}

struct Recents {
    private let defaults: UserDefaults?
    private(set) var values: [String]
    private static let key = "recentEmoji"

    init(defaults: UserDefaults = .standard, persist: Bool = !SweetEmojiApp.isLocalTest) {
        self.defaults = persist ? defaults : nil
        values = Array((defaults.stringArray(forKey: Self.key) ?? []).prefix(20))
    }

    mutating func use(_ emoji: String) {
        values.removeAll { $0 == emoji }
        values.insert(emoji, at: 0)
        values = Array(values.prefix(20))
        defaults?.set(values, forKey: Self.key)
    }
}
