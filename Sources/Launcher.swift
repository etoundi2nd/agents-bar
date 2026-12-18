import AppKit

/// Where `>_` opens an account: Herdr.app, Terminal, iTerm or Ghostty, whichever are installed.
enum Opener: String, CaseIterable {
    case herdr, terminal, iterm, ghostty

    var title: String {
        switch self {
        case .herdr: "Herdr"
        case .terminal: "Terminal"
        case .iterm: "iTerm"
        case .ghostty: "Ghostty"
        }
    }

    var bundleID: String {
        switch self {
        case .herdr: "dev.herdr.app"
        case .terminal: "com.apple.Terminal"
        case .iterm: "com.googlecode.iterm2"
        case .ghostty: "com.mitchellh.ghostty"
        }
    }

    var appURL: URL? {
        if let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID) { return url }
        // Fall back on the name, for builds with another bundle id.
        let name = self == .iterm ? "iTerm" : title
        for dir in ["/Applications", "\(NSHomeDirectory())/Applications", "/System/Applications/Utilities"] {
            let url = URL(fileURLWithPath: "\(dir)/\(name).app")
            if FileManager.default.fileExists(atPath: url.path) { return url }
        }
        return nil
    }

    var isInstalled: Bool {
        if self == .herdr { return appURL != nil && FileManager.default.isExecutableFile(atPath: Herdr.core) }
        return appURL != nil
    }

    static var installed: [Opener] { allCases.filter(\.isInstalled) }

    /// Saved choice; Herdr when it is installed, else Terminal.
    static var current: Opener {
        get {
            if let saved = UserDefaults.standard.string(forKey: "opener").flatMap(Opener.init), saved.isInstalled { return saved }
            return Opener.herdr.isInstalled ? .herdr : .terminal
        }
        set { UserDefaults.standard.set(newValue.rawValue, forKey: "opener") }
    }
}

enum Launcher {
    /// Runs `command` in an interactive zsh (so ~/.zshrc functions like claude-as exist) in the chosen app.
    static func open(_ command: String, title: String, in opener: Opener = .current) {
        switch opener {
        case .herdr:
            DispatchQueue.global(qos: .userInitiated).async {
                do {
                    try Herdr.open(command, title: title)
                } catch {
                    NSLog("Agents: Herdr failed (\(error)), opening Terminal instead")
                    DispatchQueue.main.async { open(command, title: title, in: .terminal) }
                }
            }
        case .terminal, .iterm:
            // A .command file runs in the app it is opened with.
            let file = commandFile(command)
            if let app = opener.appURL {
                NSWorkspace.shared.open([file], withApplicationAt: app, configuration: NSWorkspace.OpenConfiguration())
            } else {
                NSWorkspace.shared.open(file)
            }
        case .ghostty:
            let config = NSWorkspace.OpenConfiguration()
            config.createsNewApplicationInstance = true
            config.arguments = ["-e", "/bin/zsh", "-ic", command]
            if let app = opener.appURL { NSWorkspace.shared.openApplication(at: app, configuration: config) }
        }
    }

    static func quote(_ s: String) -> String { "'" + s.replacingOccurrences(of: "'", with: "'\\''") + "'" }

    private static func commandFile(_ command: String) -> URL {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("agents-bar", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let file = dir.appendingPathComponent("\(UUID().uuidString).command")
        let script = "#!/bin/zsh -i\nrm -f \(quote(file.path))\nclear\n\(command)\n"
        try? script.write(to: file, atomically: true, encoding: .utf8)
        try? FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: file.path)
        return file
    }
}

/// Herdr.app's core, over JSON-RPC on `herdr-core connect`: start a terminal, then add a tab for it to the
/// app's layout (the `herdr-app` doc), in the space of the home folder.
enum Herdr {
    static let core = NSHomeDirectory() + "/.local/bin/herdr-core"
    static let layoutDoc = "herdr-app"

    struct Failure: Error, CustomStringConvertible { let description: String }

    /// Apps started from launchd get a bare environment; the terminal needs these to find claude and its login.
    static var environment: [String: String] {
        let home = NSHomeDirectory()
        let path = ["\(home)/.local/bin", "/opt/homebrew/bin", "/usr/local/bin", "/usr/bin", "/bin", "/usr/sbin", "/sbin"]
        let user = NSUserName()
        return ["PATH": path.joined(separator: ":"), "HOME": home, "USER": user, "LOGNAME": user,
                "SHELL": "/bin/zsh", "LANG": "en_US.UTF-8", "LC_ALL": "en_US.UTF-8"]
    }

    static func open(_ command: String, title: String) throws {
        try ensureServer()
        let rpc = try RPC()
        defer { rpc.close() }
        _ = try rpc.call("hello", [:])
        let home = NSHomeDirectory()
        let run = try rpc.call("terminal.run", [
            "argv": ["zsh", "-ic", command], "cwd": home, "env": environment, "no_parent": true,
            "labels": ["agents-bar": "1"],
        ])
        guard let terminal = run["address"] as? String else { throw Failure(description: "terminal.run gave no address") }
        let tab = "tb" + token()
        let entry: [String: Any] = ["id": tab, "name": title, "root": [
            "id": tab, "type": "row",
            "children": [["id": "p" + token(), "type": "block", "content": ["terminal": terminal]]],
        ]]
        try editLayout(rpc) { layout in
            var spaces = layout["spaces"] as? [[String: Any]] ?? []
            if let i = spaces.firstIndex(where: { $0["machine"] == nil && ($0["folder"] as? String)?.trimmingSuffix("/") == home }) {
                var tabs = spaces[i]["tabs"] as? [[String: Any]] ?? []
                tabs.append(entry)
                spaces[i]["tabs"] = tabs
            } else {
                spaces.append(["id": "sp" + token(), "folder": home, "name": "Agents", "tabs": [entry]])
            }
            layout["spaces"] = spaces
        }
        DispatchQueue.main.async {
            if let app = Opener.herdr.appURL {
                NSWorkspace.shared.openApplication(at: app, configuration: NSWorkspace.OpenConfiguration())
            }
        }
    }

    private static func ensureServer() throws {
        if shell([core, "server", "status"]) == 0 { return }
        guard shell([core, "server", "start"]) == 0 else { throw Failure(description: "herdr-core server start failed") }
    }

    /// The app writes the same doc: a version conflict means read it again and apply the change again.
    private static func editLayout(_ rpc: RPC, _ change: (inout [String: Any]) -> Void) throws {
        for _ in 0..<10 {
            let doc = try rpc.call("doc.get", ["name": layoutDoc])
            var layout = doc["value"] as? [String: Any] ?? ["spaces": []]
            change(&layout)
            do {
                _ = try rpc.call("doc.set", ["name": layoutDoc, "value": layout, "version": doc["version"] ?? NSNull()])
                return
            } catch {
                Thread.sleep(forTimeInterval: 0.2)
            }
        }
        throw Failure(description: "Herdr layout kept changing")
    }

    @discardableResult
    private static func shell(_ argv: [String]) -> Int32 {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: argv[0])
        p.arguments = Array(argv.dropFirst())
        p.environment = environment
        p.standardOutput = FileHandle.nullDevice
        p.standardError = FileHandle.nullDevice
        do { try p.run() } catch { return -1 }
        p.waitUntilExit()
        return p.terminationStatus
    }

    private static func token() -> String {
        (0..<16).map { _ in String(format: "%02x", UInt8.random(in: 0...255)) }.joined()
    }

    final class RPC {
        let process = Process()
        let input = Pipe(), output = Pipe()
        var buffer = Data()
        var nextID = 1

        init() throws {
            process.executableURL = URL(fileURLWithPath: Herdr.core)
            process.arguments = ["connect"]
            process.environment = Herdr.environment
            process.standardInput = input
            process.standardOutput = output
            process.standardError = FileHandle.nullDevice
            try process.run()
        }

        func call(_ method: String, _ params: [String: Any]) throws -> [String: Any] {
            let id = nextID; nextID += 1
            var line = try JSONSerialization.data(withJSONObject: ["jsonrpc": "2.0", "id": id, "method": method, "params": params])
            line.append(0x0A)
            input.fileHandleForWriting.write(line)
            while true {
                guard let message = try readLine() else { throw Failure(description: "\(method): connection closed") }
                guard let obj = try? JSONSerialization.jsonObject(with: message) as? [String: Any],
                      obj["id"] as? Int == id else { continue }
                if let error = obj["error"] { throw Failure(description: "\(method): \(error)") }
                return obj["result"] as? [String: Any] ?? [:]
            }
        }

        private func readLine() throws -> Data? {
            while true {
                if let nl = buffer.firstIndex(of: 0x0A) {
                    let line = buffer[buffer.startIndex..<nl]
                    buffer.removeSubrange(buffer.startIndex...nl)
                    return Data(line)
                }
                let chunk = output.fileHandleForReading.availableData
                if chunk.isEmpty { return nil }
                buffer.append(chunk)
            }
        }

        func close() {
            try? input.fileHandleForWriting.close()
            process.waitUntilExit()
        }
    }
}

private extension String {
    func trimmingSuffix(_ s: String) -> String { hasSuffix(s) && count > 1 ? String(dropLast(s.count)) : self }
}
