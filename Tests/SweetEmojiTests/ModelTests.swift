import Foundation
import Testing
@testable import SweetEmoji

struct ModelTests {
    @Test func supportedCatalogPreservesOrderAndWholeEmoji() throws {
        let catalog = try Catalog.load()
        let emoji = catalog.groups.flatMap { $0.entries.map(\.emoji) }
        #expect(catalog.groups.compactMap(\.category) == Array(1...9))
        #expect(Array(emoji.prefix(4)) == ["😀", "😃", "😄", "😁"])
        #expect(Set(emoji).count == emoji.count)
        #expect(emoji.filter { $0.count != 1 }.isEmpty)
        #expect(emoji.filter { $0.unicodeScalars.contains(where: \.properties.isEmojiModifier) }.isEmpty)
        for sequence in ["❤️", "❤️‍🔥", "🧑‍💻", "🇫🇷", "1️⃣"] {
            #expect(emoji.contains(sequence))
        }
    }

    @Test func searchRanksBothLanguagesAndHidesRecents() throws {
        let catalog = try Catalog.load()
        let recents = ["🍕", "unknown", "🔥"]
        let sections = catalog.sections(query: "  ", recents: recents)
        #expect(sections.first?.category == 0)
        #expect(sections.first?.entries.map(\.emoji) == ["🍕", "🔥"])
        #expect(catalog.sections(query: "", recents: []).first?.category == 1)

        for (query, expected) in [(" CŒUR ", "❤️"), ("coeur", "❤️"), ("heart", "❤️"),
                                  ("fusee", "🚀"), ("rocket", "🚀"), ("viennoiserie", "🥐"),
                                  ("feu coeur", "❤️‍🔥"), ("🧑‍💻", "🧑‍💻")] {
            let results = catalog.sections(query: query, recents: recents)
            #expect(results.count == 1)
            #expect(results.first?.category == nil)
            #expect(results.first?.entries.first?.emoji == expected, "Query: \(query)")
        }
        #expect(catalog.sections(query: "zzzzzzzz", recents: recents).isEmpty)
    }

    @Test func recentsStayUniqueBoundedAndPersistent() throws {
        let suite = "SweetEmojiTests.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        var recents = Recents(defaults: defaults)
        #expect(recents.values.isEmpty)
        let choices = "😀😃😄😁😆😅🤣😂🙂🙃😉😊😇🥰😍🤩😘😗☺️😚😙".map(String.init)
        for emoji in choices { recents.use(emoji) }
        #expect(recents.values == Array(choices.suffix(20).reversed()))
        recents.use("🤣")
        let expected = ["🤣"] + choices.suffix(20).reversed().filter { $0 != "🤣" }
        #expect(Recents(defaults: defaults).values == expected)
        var preview = Recents(defaults: defaults, persist: false)
        #expect(preview.values == expected)
        preview.use("🍒")
        #expect(preview.values.first == "🍒")
        #expect(Recents(defaults: defaults).values == expected)
    }

    @Test func gridCrossesSectionsAndClampsIncompleteRows() {
        let width = GridPosition.columns
        let entry = Entry(emoji: "😀", name: "grinning face", keywords: [], category: 0)
        let groups = [width + 2, width, 1].map { Group(category: nil, entries: Array(repeating: entry, count: $0)) }
        func point(_ section: Int, _ item: Int) -> GridPosition {
            GridPosition(section: section, item: item)
        }
        let start = point(0, 0), end = point(2, 0)
        #expect(start.moved(.left, in: groups) == start)
        #expect(start.moved(.up, in: groups) == start)
        #expect(end.moved(.right, in: groups) == end)
        #expect(end.moved(.down, in: groups) == end)
        #expect(point(0, 5).moved(.down, in: groups) == point(0, width + 1))
        #expect(point(0, width + 1).moved(.up, in: groups) == point(0, 1))
        #expect(point(0, width + 1).moved(.right, in: groups) == point(1, 0))
        #expect(point(1, 0).moved(.left, in: groups) == point(0, width + 1))
        #expect(point(1, 5).moved(.up, in: groups) == point(0, width + 1))
        #expect(point(1, 5).moved(.down, in: groups) == end)
    }
}
