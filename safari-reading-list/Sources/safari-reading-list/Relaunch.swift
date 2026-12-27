import ArgumentParser
import Foundation

/// Access to protected folders is checked against the responsible process. Run from a
/// terminal, that is the terminal, which should not need the permission.
/// Launched by LaunchServices, the app is responsible for itself, so a terminal
/// invocation goes round through `open` and relays what the app printed.
struct Launch: ParsableArguments {
    /// Where the relaunched app writes its exit status, since `open` does not
    /// pass it on. Its presence means this process is the relaunched one.
    @Option(help: .hidden)
    var statusFile: String?

    /// Runs `body` in the app, relaunching through LaunchServices first when
    /// this is a terminal invocation.
    func run(command: any ParsableCommand.Type, _ body: () throws -> Void) throws {
        guard let statusFile else {
            try Relaunch.throughLaunchServices(arguments: Array(CommandLine.arguments.dropFirst()))
            return
        }
        do {
            try body()
            try? "0".write(toFile: statusFile, atomically: true, encoding: .utf8)
        } catch {
            let code = command.exitCode(for: error).rawValue
            try? String(code).write(toFile: statusFile, atomically: true, encoding: .utf8)
            throw error
        }
    }
}

enum Relaunch {
    static func throughLaunchServices(arguments: [String]) throws {
        // The bin entry is a symlink, and Bundle.main does not see through it.
        let bundle = URL(fileURLWithPath: Bundle.main.executablePath ?? "")
            .resolvingSymlinksInPath()
            .deletingLastPathComponent()  // MacOS
            .deletingLastPathComponent()  // Contents
            .deletingLastPathComponent()
        guard bundle.pathExtension == "app" else {
            throw ValidationError(
                "not running from inside safari-reading-list.app; install it with skagedal-tools' install")
        }
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("safari-reading-list-\(ProcessInfo.processInfo.processIdentifier)")
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let out = directory.appendingPathComponent("stdout")
        let err = directory.appendingPathComponent("stderr")
        let status = directory.appendingPathComponent("status")

        let open = Process()
        open.executableURL = URL(fileURLWithPath: "/usr/bin/open")
        // -W waits, -g keeps it in the background, -n starts a fresh instance
        // so the arguments reach it.
        open.arguments =
            ["-W", "-g", "-n", "--stdout", out.path, "--stderr", err.path, bundle.path, "--args"]
            + arguments + ["--status-file", status.path]
        let openErrors = Pipe()
        open.standardError = openErrors
        try open.run()
        open.waitUntilExit()

        FileHandle.standardOutput.write((try? Data(contentsOf: out)) ?? Data())
        FileHandle.standardError.write((try? Data(contentsOf: err)) ?? Data())
        // open's own status is no guide: when the app exits before -W starts
        // watching it, open fails although the app did its work.
        guard let text = try? String(contentsOf: status, encoding: .utf8), let code = Int32(text) else {
            FileHandle.standardError.write(openErrors.fileHandleForReading.readDataToEndOfFile())
            throw ExitCode(1)
        }
        if code != 0 {
            throw ExitCode(code)
        }
    }
}
