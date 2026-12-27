import AppKit
import ArgumentParser
import Foundation

@main
struct SafariReadingList: ParsableCommand {
    static let configuration = CommandConfiguration(
        commandName: "safari-reading-list",
        abstract: "List and remove the items in Safari's Reading List.",
        discussion: """
            Safari keeps the Reading List in ~/Library/Safari/Bookmarks.plist, which \
            macOS protects. Run `safari-reading-list authorize` once to grant this \
            tool's app access to ~/Library/Safari.
            """,
        subcommands: [List.self, Remove.self, Authorize.self],
        defaultSubcommand: List.self
    )
}

struct Source: ParsableArguments {
    @Option(help: "Read another bookmarks file instead of Safari's, without going through the app.")
    var path: String?

    var resolved: String { path ?? Bookmarks.defaultPath }
}

/// Runs `body` directly for a file given with --path, and in the app otherwise.
func inApp(
    _ launch: Launch, _ source: Source, _ command: any ParsableCommand.Type, _ body: () throws -> Void
)
    throws
{
    if source.path != nil {
        try body()
    } else {
        try launch.run(command: command, body)
    }
}

struct List: ParsableCommand {
    static let configuration = CommandConfiguration(
        abstract: "Print the Reading List, newest first.",
        discussion: "As TSV, one item a line: added, url, title. Dates are ISO 8601 in local time."
    )

    @Flag(help: "Print a JSON array with every field, the preview text included.")
    var json = false

    @OptionGroup var source: Source
    @OptionGroup var launch: Launch

    func run() throws {
        try inApp(launch, source, Self.self) {
            let items = try Bookmarks.load(path: source.resolved).items.sorted {
                ($0.added ?? .distantPast) > ($1.added ?? .distantPast)
            }
            print(json ? try Output.json(items) : Output.tsv(items), terminator: "")
        }
    }
}

struct Remove: ParsableCommand {
    static let configuration = CommandConfiguration(
        abstract: "Remove items from the Reading List by URL.",
        discussion: """
            Safari must not be running, since it would write its own copy of the list \
            back over the change. The bookmarks file is copied to \(Backup.directory.path) \
            before it is changed. Nothing is changed unless every URL is in the list.
            """
    )

    @Argument(help: "The URLs, exactly as `list` prints them.")
    var urls: [String]

    @Flag(help: "Print what would be removed, and change nothing.")
    var dryRun = false

    @OptionGroup var source: Source
    @OptionGroup var launch: Launch

    func run() throws {
        try inApp(launch, source, Self.self) {
            let path = source.resolved
            if source.path == nil, !dryRun,
                !NSRunningApplication.runningApplications(withBundleIdentifier: "com.apple.Safari").isEmpty
            {
                throw ValidationError("Safari is running; quit it first, or it will put the items back")
            }
            var bookmarks = try Bookmarks.load(path: path)
            let removed = try bookmarks.remove(urls: urls)
            if !dryRun {
                let backup = try Backup.copy(path)
                try Writer.replace(path, with: try bookmarks.serialized())
                FileHandle.standardError.write(Data("backed up to \(backup.path)\n".utf8))
            }
            print(Output.tsv(removed), terminator: "")
        }
    }
}

struct Authorize: ParsableCommand {
    static let configuration = CommandConfiguration(
        abstract: "Open the settings to grant the app access to ~/Library/Safari, and show the app.",
        discussion: """
            macOS never prompts for this; it is granted by hand. Add the app under \
            Full Disk Access, and when macOS offers to, choose Choose Folders and pick \
            ~/Library/Safari rather than bypassing system protections.
            """
    )

    func run() throws {
        let app = URL(fileURLWithPath: Bundle.main.executablePath ?? "")
            .resolvingSymlinksInPath()
            .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        guard app.pathExtension == "app" else {
            throw ValidationError(
                "not running from inside safari-reading-list.app; install it with skagedal-tools' install")
        }
        let settings =
            "x-apple.systempreferences:com.apple.settings.PrivacySecurity.extension?Privacy_AllFiles"
        NSWorkspace.shared.open(URL(string: settings)!)
        NSWorkspace.shared.activateFileViewerSelecting([app])
        print(
            """
            Add \(app.path) to Full Disk Access: drag it from Finder into the list, or press + and choose it.
            When macOS offers it, click Choose Folders, not Bypass System Protections.
            In the folder picker, press ⌘⇧G, type ~/Library/Safari and choose that folder.
            """
        )
    }
}

enum Output {
    static func date(_ date: Date?) -> String {
        guard let date else { return "" }
        let formatter = ISO8601DateFormatter()
        formatter.timeZone = .current
        return formatter.string(from: date)
    }

    static func tsv(_ items: [ReadingListItem]) -> String {
        items.map { item in
            [date(item.added), item.url, item.title]
                .map {
                    $0.replacingOccurrences(of: "\t", with: " ").replacingOccurrences(of: "\n", with: " ")
                }
                .joined(separator: "\t") + "\n"
        }.joined()
    }

    static func json(_ items: [ReadingListItem]) throws -> String {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        encoder.dateEncodingStrategy = .custom { value, encoder in
            var container = encoder.singleValueContainer()
            try container.encode(date(value))
        }
        return String(decoding: try encoder.encode(items), as: UTF8.self) + "\n"
    }
}

enum Backup {
    static var directory: URL {
        let state =
            ProcessInfo.processInfo.environment["XDG_STATE_HOME"].map { URL(fileURLWithPath: $0) }
            ?? FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".local/state")
        return state.appendingPathComponent("skagedal-tools/safari-reading-list/backups")
    }

    static func copy(_ path: String) throws -> URL {
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let formatter = DateFormatter()
        formatter.dateFormat = "yyyyMMdd-HHmmss"
        let name = URL(fileURLWithPath: path).deletingPathExtension().lastPathComponent
        let target = directory.appendingPathComponent("\(name)-\(formatter.string(from: Date())).plist")
        try FileManager.default.copyItem(at: URL(fileURLWithPath: path), to: target)
        return target
    }
}

enum Writer {
    /// Writes beside the file and swaps it in, so a reader never sees half a file.
    static func replace(_ path: String, with data: Data) throws {
        let original = URL(fileURLWithPath: path)
        let temporary = original.deletingLastPathComponent()
            .appendingPathComponent(".\(original.lastPathComponent).safari-reading-list")
        try data.write(to: temporary)
        _ = try FileManager.default.replaceItemAt(original, withItemAt: temporary)
    }
}
