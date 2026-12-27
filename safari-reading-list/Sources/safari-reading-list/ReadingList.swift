import Foundation

struct ReadingListItem: Encodable, Equatable {
    let url: String
    let title: String
    let preview: String?
    let added: Date?
    let fetched: Date?
    let viewed: Date?
}

enum ReadingListError: Error, CustomStringConvertible {
    case noPermission(path: String)
    case unreadable(path: String, reason: String)
    case notFound([String])

    var description: String {
        switch self {
        case .noPermission(let path):
            return """
                cannot read \(path): safari-reading-list.app needs access to ~/Library/Safari. \
                Run `safari-reading-list authorize` to open the settings pane and show the app.
                """
        case .unreadable(let path, let reason):
            return "cannot read \(path): \(reason)"
        case .notFound(let urls):
            return "not in the Reading List: \(urls.joined(separator: ", "))"
        }
    }
}

/// Safari's bookmarks, as the property list it keeps them in. The Reading List
/// is the top-level folder titled `com.apple.ReadingList`.
struct Bookmarks {
    static let readingListTitle = "com.apple.ReadingList"
    static var defaultPath: String {
        FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(
            "Library/Safari/Bookmarks.plist"
        ).path
    }

    private(set) var root: NSMutableDictionary
    let format: PropertyListSerialization.PropertyListFormat

    init(data: Data) throws {
        var format = PropertyListSerialization.PropertyListFormat.binary
        let plist = try PropertyListSerialization.propertyList(
            from: data, options: .mutableContainersAndLeaves, format: &format)
        guard let root = plist as? NSMutableDictionary else {
            throw ReadingListError.unreadable(path: "", reason: "the top level is not a dictionary")
        }
        self.root = root
        self.format = format
    }

    static func load(path: String) throws -> Bookmarks {
        let data: Data
        do {
            data = try Data(contentsOf: URL(fileURLWithPath: path))
        } catch let error as CocoaError where error.code == .fileReadNoPermission {
            throw ReadingListError.noPermission(path: path)
        } catch {
            throw ReadingListError.unreadable(path: path, reason: error.localizedDescription)
        }
        return try Bookmarks(data: data)
    }

    func serialized() throws -> Data {
        try PropertyListSerialization.data(fromPropertyList: root, format: format, options: 0)
    }

    private var readingListChildren: NSMutableArray? {
        let folders = root["Children"] as? NSMutableArray ?? []
        for case let folder as NSMutableDictionary in folders
        where folder["Title"] as? String == Self.readingListTitle {
            if folder["Children"] == nil {
                folder["Children"] = NSMutableArray()
            }
            return folder["Children"] as? NSMutableArray
        }
        return nil
    }

    /// In Safari's own order, newest first.
    var items: [ReadingListItem] {
        (readingListChildren ?? []).compactMap { child in
            guard let child = child as? NSDictionary, let url = child["URLString"] as? String else {
                return nil
            }
            let uri = child["URIDictionary"] as? NSDictionary
            let meta = child["ReadingList"] as? NSDictionary
            return ReadingListItem(
                url: url,
                title: HTML.unescape(uri?["title"] as? String ?? ""),
                preview: meta?["PreviewText"] as? String,
                added: meta?["DateAdded"] as? Date,
                fetched: meta?["DateLastFetched"] as? Date,
                viewed: meta?["DateLastViewed"] as? Date
            )
        }
    }

    /// Removes every entry whose URL is one of `urls`, exactly as Safari stores
    /// it. Throws without changing anything when one of them is not there.
    mutating func remove(urls: [String]) throws -> [ReadingListItem] {
        guard let children = readingListChildren else { throw ReadingListError.notFound(urls) }
        let present = Set(items.map(\.url))
        let missing = urls.filter { !present.contains($0) }
        guard missing.isEmpty else { throw ReadingListError.notFound(missing) }
        let wanted = Set(urls)
        let removed = items.filter { wanted.contains($0.url) }
        let keep = children.filter { child in
            guard let url = (child as? NSDictionary)?["URLString"] as? String else { return true }
            return !wanted.contains(url)
        }
        children.setArray(keep)
        return removed
    }
}

/// Safari stores some titles with their HTML entities still in them.
enum HTML {
    static func unescape(_ text: String) -> String {
        guard text.contains("&") else { return text }
        var result = text
        for (entity, character) in [
            ("&lt;", "<"), ("&gt;", ">"), ("&quot;", "\""), ("&#39;", "'"), ("&apos;", "'"), ("&amp;", "&"),
        ] {
            result = result.replacingOccurrences(of: entity, with: character)
        }
        return result
    }
}
