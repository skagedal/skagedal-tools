import Foundation
import Testing

@testable import safari_reading_list

private func item(_ url: String, _ title: String, added: Date) -> [String: Any] {
    [
        "URLString": url,
        "WebBookmarkType": "WebBookmarkTypeLeaf",
        "URIDictionary": ["title": title],
        "ReadingList": ["DateAdded": added, "PreviewText": "Preview of \(title)"],
    ]
}

private func fixture() throws -> Data {
    let plist: [String: Any] = [
        "Title": "",
        "Children": [
            [
                "Title": "BookmarksBar",
                "Children": [item("https://example.com/bar", "In the bar", added: Date())],
            ],
            [
                "Title": "com.apple.ReadingList",
                "Children": [
                    item(
                        "https://example.com/b", "Second", added: Date(timeIntervalSince1970: 2_000_000_000)),
                    item("https://example.com/a", "First", added: Date(timeIntervalSince1970: 1_900_000_000)),
                ],
            ],
        ],
    ]
    return try PropertyListSerialization.data(fromPropertyList: plist, format: .binary, options: 0)
}

@Test func listsOnlyTheReadingList() throws {
    let items = try Bookmarks(data: try fixture()).items
    #expect(items.map(\.url) == ["https://example.com/b", "https://example.com/a"])
    #expect(items[0].title == "Second")
    #expect(items[0].preview == "Preview of Second")
    #expect(items[0].added == Date(timeIntervalSince1970: 2_000_000_000))
}

@Test func removesAndKeepsEverythingElse() throws {
    var bookmarks = try Bookmarks(data: try fixture())
    let removed = try bookmarks.remove(urls: ["https://example.com/b"])
    #expect(removed.map(\.url) == ["https://example.com/b"])

    let reread = try Bookmarks(data: try bookmarks.serialized())
    #expect(reread.format == .binary)
    #expect(reread.items.map(\.url) == ["https://example.com/a"])
    let bar = (reread.root["Children"] as? [[String: Any]])?.first?["Children"] as? [[String: Any]]
    #expect(bar?.first?["URLString"] as? String == "https://example.com/bar")
}

@Test func removesNothingWhenAUrlIsMissing() throws {
    var bookmarks = try Bookmarks(data: try fixture())
    #expect(throws: ReadingListError.self) {
        try bookmarks.remove(urls: ["https://example.com/a", "https://example.com/missing"])
    }
    #expect(bookmarks.items.count == 2)
}

@Test func tsvHasOneLinePerItem() throws {
    let tsv = Output.tsv(try Bookmarks(data: try fixture()).items)
    let lines = tsv.split(separator: "\n")
    #expect(lines.count == 2)
    #expect(
        lines[0].split(separator: "\t").map(String.init).dropFirst() == [
            "https://example.com/b", "Second",
        ])
}

@Test func unescapesTitles() {
    #expect(HTML.unescape("Look &amp; feel &lt;3") == "Look & feel <3")
    #expect(HTML.unescape("&amp;lt;") == "&lt;")
}
