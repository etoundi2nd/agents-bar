import AppKit
import SwiftUI

// MARK: - State

final class Store: ObservableObject {
    @Published var accounts: [Account] = []
    @Published var tokensToday = 0
    @Published var favorite: String {
        didSet { UserDefaults.standard.set(favorite, forKey: "favorite") }
    }

    private let counter = TokenCounter()
    private let queue = DispatchQueue(label: "agents.refresh", qos: .utility)
    private var busy = false

    init(demo: Bool = false) {
        favorite = UserDefaults.standard.string(forKey: "favorite") ?? ""
        if demo { loadDemo(); return }
        refresh(tokens: true)
        Timer.scheduledTimer(withTimeInterval: 30, repeats: true) { [weak self] _ in self?.refresh(tokens: false) }
        Timer.scheduledTimer(withTimeInterval: 120, repeats: true) { [weak self] _ in self?.refresh(tokens: true) }
    }

    func refresh(tokens: Bool) {
        queue.async { [self] in
            var list = ClaudeAccounts.load()
            if let codex = CodexAccount.load() { list.append(codex) }
            let total = tokens ? counter.update() : nil
            DispatchQueue.main.async { [self] in
                accounts = list
                if let total { tokensToday = total }
                if favorite.isEmpty || !list.contains(where: { $0.id == favorite }) {
                    favorite = list.first(where: { $0.provider == .claude })?.id ?? ""
                }
            }
        }
    }

    /// Made-up accounts for the README picture.
    private func loadDemo() {
        let now = Date(), h = 3600.0, d = 86400.0
        func w(_ label: String, _ pct: Double, _ left: Double) -> Window {
            Window(label: label, usedPercent: pct, resetsAt: now.addingTimeInterval(left + 30),
                   length: label == "Weekly" ? 7 * d : 5 * h)
        }
        accounts = [
            Account(id: "work", provider: .claude, label: "work", plan: "Max 20x",
                    windows: [w("Session", 38, 2 * h + 15 * 60), w("Weekly", 52, 2 * d + 4 * h)],
                    updatedAt: now, note: nil, staleReason: nil, launch: "claude-as work"),
            Account(id: "personal", provider: .claude, label: "personal", plan: "Max 5x",
                    windows: [w("Weekly", 93, 1 * d + 10 * h)],
                    updatedAt: now, note: nil, staleReason: nil, launch: "claude-as personal"),
            Account(id: "side", provider: .claude, label: "side", plan: "Pro",
                    windows: [w("Weekly", 4, 6 * d + 8 * h)],
                    updatedAt: now, note: nil, staleReason: "Last update 2d 3h ago", launch: "claude-as side"),
            Account(id: "codex", provider: .codex, label: "", plan: "Pro",
                    windows: [w("Weekly", 46, 3 * d + 21 * h)],
                    updatedAt: now, note: nil, staleReason: nil, launch: "codex"),
        ]
        tokensToday = 28_200_000
        favorite = "work"
    }

    var favoriteLaunch: String { accounts.first { $0.id == favorite }?.launch ?? "claude" }

    enum Idea { case theme, plugin, app, game }

    func make(_ idea: Idea) {
        let prompt: String
        switch idea {
        case .theme: prompt = "Make me a new theme for Claude Code. Ask me two questions about the look I want, then build it."
        case .plugin: prompt = "Make me a Claude Code plugin. Ask me what I want it to do, then build it."
        case .app: prompt = "Make me a small app. Ask me what it should do, then build and run it."
        case .game: prompt = "Make me a small original game I can play in the browser. Surprise me."
        }
        let dir = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("development/personal/playground").path
        Terminal.run("mkdir -p \(Terminal.quote(dir)) && cd \(Terminal.quote(dir)) && \(favoriteLaunch) \(Terminal.quote(prompt))")
    }

    func showMenu() {
        let menu = NSMenu()
        func add(_ title: String, _ on: Bool = false, _ action: @escaping () -> Void) {
            let item = NSMenuItem(title: title, action: #selector(MenuAction.run), keyEquivalent: "")
            let target = MenuAction(action); item.target = target; item.representedObject = target
            item.state = on ? .on : .off
            menu.addItem(item)
        }
        add("Open profiles file") { self.openProfiles() }
        add("Refresh now") { self.refresh(tokens: true) }
        menu.addItem(.separator())
        add("Open at login", LoginItem.isOn) { LoginItem.set(!LoginItem.isOn) }
        menu.addItem(.separator())
        add("Quit Agents") { NSApp.terminate(nil) }
        menu.popUp(positioning: nil, at: NSEvent.mouseLocation, in: nil)
    }

    func openProfiles() {
        let url = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".claude-shared/profiles")
        NSWorkspace.shared.open(FileManager.default.fileExists(atPath: url.path) ? url : url.deletingLastPathComponent())
    }

    /// New Claude account: folder ~/.claude-<name>, a line in the profiles file, then `claude-as <name>` to /login.
    func addAccount() {
        NSApp.activate(ignoringOtherApps: true)
        let alert = NSAlert()
        alert.messageText = "Add a Claude account"
        alert.informativeText = "A name for the profile (letters, digits, dashes). Its folder is ~/.claude-<name>; Claude opens in Terminal so you can /login."
        let field = NSTextField(frame: NSRect(x: 0, y: 0, width: 240, height: 24))
        field.placeholderString = "work"
        alert.accessoryView = field
        alert.addButton(withTitle: "Add")
        alert.addButton(withTitle: "Cancel")
        alert.window.initialFirstResponder = field
        guard alert.runModal() == .alertFirstButtonReturn else { return }
        let name = field.stringValue.lowercased().trimmingCharacters(in: .whitespaces)
        guard name.range(of: #"^[a-z0-9][a-z0-9-]*$"#, options: .regularExpression) != nil else { NSSound.beep(); return }

        let home = FileManager.default.homeDirectoryForCurrentUser
        try? FileManager.default.createDirectory(at: home.appendingPathComponent(".claude-\(name)"), withIntermediateDirectories: true)
        let profiles = home.appendingPathComponent(".claude-shared/profiles")
        if var text = try? String(contentsOf: profiles, encoding: .utf8), !text.contains("~/.claude-\(name) ") {
            // Same groups as the first profile listed.
            let group = text.split(separator: "\n").first { !$0.hasPrefix("#") && !$0.trimmingCharacters(in: .whitespaces).isEmpty }
                .flatMap { $0.split(separator: " ", omittingEmptySubsequences: true).dropFirst().first }
                .map(String.init) ?? ""
            if !text.hasSuffix("\n") { text += "\n" }
            text += "~/.claude-\(name)    \(group)    # claude-\(name), added by Agents\n"
            try? text.write(to: profiles, atomically: true, encoding: .utf8)
            Terminal.run("claude-as \(name)")
        } else {
            Terminal.run("CLAUDE_CONFIG_DIR=\(Terminal.quote(home.appendingPathComponent(".claude-\(name)").path)) claude")
        }
        refresh(tokens: false)
    }
}

final class MenuAction: NSObject {
    let action: () -> Void
    init(_ action: @escaping () -> Void) { self.action = action }
    @objc func run() { action() }
}

// MARK: - Terminal

enum Terminal {
    static func quote(_ s: String) -> String { "'" + s.replacingOccurrences(of: "'", with: "'\\''") + "'" }

    /// Runs the command in a new Terminal window through an interactive zsh, so ~/.zshrc functions (claude-as) exist.
    static func run(_ command: String) {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("agents-bar", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let file = dir.appendingPathComponent("\(UUID().uuidString).command")
        let script = "#!/bin/zsh -i\nrm -f \(quote(file.path))\nclear\n\(command)\n"
        try? script.write(to: file, atomically: true, encoding: .utf8)
        try? FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: file.path)
        NSWorkspace.shared.open(file)
    }
}

// MARK: - Open at login (a LaunchAgent, works without a signed build)

enum LoginItem {
    static let label = "dev.agents-bar"
    static var plist: URL {
        FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/LaunchAgents/\(label).plist")
    }
    static var isOn: Bool { FileManager.default.fileExists(atPath: plist.path) }

    static func set(_ on: Bool) {
        if on {
            let dict: [String: Any] = [
                "Label": label,
                "ProgramArguments": ["/usr/bin/open", "-a", Bundle.main.bundlePath],
                "RunAtLoad": true,
                "ProcessType": "Interactive",
            ]
            try? FileManager.default.createDirectory(at: plist.deletingLastPathComponent(), withIntermediateDirectories: true)
            (dict as NSDictionary).write(to: plist, atomically: true)
        } else {
            try? FileManager.default.removeItem(at: plist)
        }
    }
}

// MARK: - Menu bar item and panel

final class Panel: NSPanel {
    override var canBecomeKey: Bool { true }
}

final class AppDelegate: NSObject, NSApplicationDelegate {
    let store = Store()
    var item: NSStatusItem!
    var panel: Panel!
    var monitor: Any?

    func applicationDidFinishLaunching(_ note: Notification) {
        if !LoginItem.isOn && !UserDefaults.standard.bool(forKey: "loginAsked") {
            UserDefaults.standard.set(true, forKey: "loginAsked")
            LoginItem.set(true)
        }
        item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        item.button?.image = Self.menuBarIcon()
        item.button?.target = self
        item.button?.action = #selector(toggle)

        panel = Panel(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: true)
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = true
        panel.level = .popUpMenu
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        let host = NSHostingView(rootView: PanelView(store: store))
        host.sizingOptions = [.preferredContentSize]
        panel.contentView = host
        NotificationCenter.default.addObserver(self, selector: #selector(close), name: NSWindow.didResignKeyNotification, object: panel)
    }

    @objc func toggle() { panel.isVisible ? close() : open() }

    func open() {
        store.refresh(tokens: true)
        guard let button = item.button, let frame = button.window?.convertToScreen(button.frame) else { return }
        let size = panel.contentView!.fittingSize
        let screen = button.window?.screen?.visibleFrame ?? .zero
        var x = frame.midX - size.width / 2
        x = min(max(x, screen.minX + 6), screen.maxX - size.width - 6)
        panel.setFrame(NSRect(x: x, y: frame.minY - size.height - 6, width: size.width, height: size.height), display: true)
        panel.makeKeyAndOrderFront(nil)
        item.button?.highlight(true)
        monitor = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown]) { [weak self] _ in self?.close() }
    }

    @objc func close() {
        panel.orderOut(nil)
        item.button?.highlight(false)
        if let monitor { NSEvent.removeMonitor(monitor) }
        monitor = nil
    }

    /// The robot head, as a template image so it follows the menu bar's colour.
    static func menuBarIcon() -> NSImage {
        let image = NSImage(size: NSSize(width: 18, height: 18), flipped: true) { _ in
            NSColor.black.setFill()
            NSBezierPath(ovalIn: NSRect(x: 7.6, y: 0.8, width: 2.8, height: 2.8)).fill()
            NSBezierPath(rect: NSRect(x: 8.5, y: 3, width: 1, height: 3)).fill()
            NSBezierPath(roundedRect: NSRect(x: 0.6, y: 8.5, width: 2, height: 5), xRadius: 1, yRadius: 1).fill()
            NSBezierPath(roundedRect: NSRect(x: 15.4, y: 8.5, width: 2, height: 5), xRadius: 1, yRadius: 1).fill()
            let head = NSBezierPath(roundedRect: NSRect(x: 2.2, y: 5.6, width: 13.6, height: 11), xRadius: 4, yRadius: 4)
            let face = NSBezierPath(roundedRect: NSRect(x: 4.4, y: 8.2, width: 9.2, height: 5.6), xRadius: 2.2, yRadius: 2.2)
            head.append(face.reversed)
            head.fill()
            NSBezierPath(ovalIn: NSRect(x: 6, y: 9.9, width: 2, height: 2)).fill()
            NSBezierPath(ovalIn: NSRect(x: 10, y: 9.9, width: 2, height: 2)).fill()
            return true
        }
        image.isTemplate = true
        return image
    }
}

@main
@MainActor enum Main {
    static func main() {
        let app = NSApplication.shared
        if let i = CommandLine.arguments.firstIndex(of: "--snapshot"), i + 1 < CommandLine.arguments.count {
            Snapshot.write(to: CommandLine.arguments[i + 1], demo: CommandLine.arguments.contains("--demo")); return
        }
        let delegate = AppDelegate()
        app.delegate = delegate
        app.setActivationPolicy(.accessory)
        app.run()
    }
}

/// `Agents --snapshot out.png [--demo]` renders the panel to a picture, to check the look without clicking.
@MainActor enum Snapshot {
    static func write(to path: String, demo: Bool) {
        let store = Store(demo: demo)
        let done = Date().addingTimeInterval(4)
        while Date() < done { RunLoop.main.run(until: Date().addingTimeInterval(0.2)) }
        let renderer = ImageRenderer(content: PanelView(store: store))
        renderer.scale = 2
        guard let image = renderer.nsImage, let tiff = image.tiffRepresentation,
              let png = NSBitmapImageRep(data: tiff)?.representation(using: .png, properties: [:]) else { return }
        try? png.write(to: URL(fileURLWithPath: path))
    }
}
