import Foundation

// MARK: - Model

struct Window: Hashable {
    let label: String          // "Session" or "Weekly"
    let usedPercent: Double    // 0…100
    let resetsAt: Date
    let length: TimeInterval   // 5 h or 7 d, for the pace marker

    var remaining: TimeInterval { max(0, resetsAt.timeIntervalSinceNow) }
    /// Fraction of the window already elapsed: where usage "should" be at an even pace.
    var pace: Double { min(1, max(0, 1 - remaining / length)) }
}

enum Provider: String { case claude, codex }

struct Account: Identifiable, Hashable {
    let id: String             // profile name: "bilendo", "frank", "codex"
    let provider: Provider
    let label: String          // shown next to the name, e.g. "bilendo"
    let plan: String           // "Max 5x", "Team", "Pro"
    let windows: [Window]
    let updatedAt: Date?
    let note: String?          // footer line under the bars
    let staleReason: String?   // shown behind the ⓘ
    let launch: String         // shell command that opens this account
}

// MARK: - Claude accounts (~/.claude-<name>)

enum ClaudeAccounts {
    static let home = FileManager.default.homeDirectoryForCurrentUser

    /// Config folders in the order of ~/.claude-shared/profiles, else every ~/.claude-* with a usage.json.
    static func folders() -> [URL] {
        var dirs: [URL] = []
        let profiles = home.appendingPathComponent(".claude-shared/profiles")
        if let text = try? String(contentsOf: profiles, encoding: .utf8) {
            for line in text.split(separator: "\n") {
                let trimmed = line.trimmingCharacters(in: .whitespaces)
                guard !trimmed.hasPrefix("#"), let first = trimmed.split(separator: " ").first else { continue }
                let path = String(first).replacingOccurrences(of: "~", with: home.path)
                dirs.append(URL(fileURLWithPath: path))
            }
        }
        if dirs.isEmpty {
            let all = (try? FileManager.default.contentsOfDirectory(atPath: home.path)) ?? []
            dirs = all.filter { $0 == ".claude" || $0.hasPrefix(".claude-") }.sorted()
                .map { home.appendingPathComponent($0) }
        }
        return dirs.filter { FileManager.default.fileExists(atPath: $0.appendingPathComponent("usage.json").path) }
    }

    static func name(of dir: URL) -> String {
        let last = dir.lastPathComponent
        return last == ".claude" ? "default" : String(last.dropFirst(".claude-".count))
    }

    static func load() -> [Account] {
        var seenEmails = Set<String>()
        var result: [Account] = []
        // Named profiles first, so the plain ~/.claude (same login as one of them) is the one dropped.
        let dirs = folders().sorted { ($0.lastPathComponent == ".claude" ? 1 : 0) < ($1.lastPathComponent == ".claude" ? 1 : 0) }
        for dir in dirs {
            let name = name(of: dir)
            let configFile = dir.lastPathComponent == ".claude"
                ? home.appendingPathComponent(".claude.json")
                : dir.appendingPathComponent(".claude.json")
            let oauth = (readJSON(configFile)?["oauthAccount"] as? [String: Any]) ?? [:]
            if let email = oauth["emailAddress"] as? String {
                if seenEmails.contains(email) { continue }
                seenEmails.insert(email)
            }
            guard let usage = readJSON(dir.appendingPathComponent("usage.json")) else { continue }
            let at = (usage["at"] as? Double).map { Date(timeIntervalSince1970: $0) }
            let limits = usage["rate_limits"] as? [String: Any] ?? [:]
            var windows: [Window] = []
            var stale: [String] = []
            for (key, label, length) in [("five_hour", "Session", 5.0 * 3600), ("seven_day", "Weekly", 7.0 * 86400)] {
                guard let w = limits[key] as? [String: Any],
                      let pct = (w["used_percentage"] as? Double) ?? (w["used_percentage"] as? Int).map(Double.init),
                      let reset = w["resets_at"] as? Double else { continue }
                let resetsAt = Date(timeIntervalSince1970: reset)
                if resetsAt > Date() {
                    // An idle session window says nothing: show it only while something is used.
                    if label == "Session" && pct < 1 { continue }
                    windows.append(Window(label: label, usedPercent: pct, resetsAt: resetsAt, length: length))
                } else if label == "Weekly" {
                    stale.append("Weekly window reset since the last update")
                    windows.append(Window(label: label, usedPercent: 0, resetsAt: resetsAt, length: length))
                }
            }
            if let at, Date().timeIntervalSince(at) > 6 * 3600 {
                stale.insert("Last update \(Format.ago(at))", at: 0)
            }
            let note = windows.contains { $0.resetsAt <= Date() }
                ? "reset · not used since \((at ?? Date()).formatted(.dateTime.day().month()))" : nil
            let launch = dir.lastPathComponent == ".claude" ? "claude" : "claude-as \(name)"
            result.append(Account(
                id: name, provider: .claude, label: name, plan: plan(oauth),
                windows: windows, updatedAt: at, note: note,
                staleReason: stale.isEmpty ? nil : stale.joined(separator: "\n"), launch: launch))
        }
        return result
    }

    static func plan(_ oauth: [String: Any]) -> String {
        let tier = (oauth["userRateLimitTier"] as? String) ?? (oauth["organizationRateLimitTier"] as? String) ?? ""
        let org = oauth["organizationType"] as? String ?? ""
        if let r = tier.range(of: #"max_(\d+)x"#, options: .regularExpression) {
            return "Max " + tier[r].dropFirst(4)
        }
        if org.contains("team") { return "Team" }
        if org.contains("enterprise") { return "Enterprise" }
        if org.contains("pro") { return "Pro" }
        return org.contains("max") ? "Max" : ""
    }
}

// MARK: - Codex (~/.codex/sessions, rate limits in token_count events)

enum CodexAccount {
    static let root = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".codex/sessions")

    static func load() -> Account? {
        guard let file = newestFile(in: root) else { return nil }
        guard let data = try? Data(contentsOf: file), let text = String(data: data, encoding: .utf8) else { return nil }
        for line in text.split(separator: "\n").reversed() {
            guard line.contains("rate_limits"),
                  let obj = try? JSONSerialization.jsonObject(with: Data(line.utf8)) as? [String: Any],
                  let payload = obj["payload"] as? [String: Any],
                  let limits = payload["rate_limits"] as? [String: Any] else { continue }
            let eventTime = (obj["timestamp"] as? String).flatMap(Format.parseISO) ?? Date()
            var windows: [Window] = []
            for (key, fallback) in [("primary", "Session"), ("secondary", "Weekly")] {
                guard let w = limits[key] as? [String: Any], let pct = number(w["used_percent"]) else { continue }
                let minutes = number(w["window_minutes"]) ?? (key == "primary" ? 300 : 10080)
                let reset: Date
                if let at = number(w["resets_at"]) { reset = Date(timeIntervalSince1970: at) }
                else if let s = number(w["resets_in_seconds"]) { reset = eventTime.addingTimeInterval(s) }
                else { continue }
                guard reset > Date() else { continue }
                let label = minutes >= 1440 ? "Weekly" : fallback
                if label == "Session" && pct < 1 { continue }
                windows.append(Window(label: label, usedPercent: pct, resetsAt: reset, length: minutes * 60))
            }
            let plan = (limits["plan_type"] as? String)?.capitalized ?? ""
            return Account(id: "codex", provider: .codex, label: "", plan: plan, windows: windows,
                           updatedAt: eventTime, note: nil, staleReason: nil, launch: "codex")
        }
        return nil
    }

    static func number(_ v: Any?) -> Double? {
        if let d = v as? Double { return d }
        if let i = v as? Int { return Double(i) }
        return nil
    }

    static func newestFile(in dir: URL) -> URL? {
        guard let e = FileManager.default.enumerator(at: dir, includingPropertiesForKeys: [.contentModificationDateKey]) else { return nil }
        var best: (URL, Date)?
        for case let url as URL in e where url.pathExtension == "jsonl" {
            let d = (try? url.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate) ?? .distantPast
            if best == nil || d > best!.1 { best = (url, d) }
        }
        return best?.0
    }
}

// MARK: - Tokens today (all transcripts of all accounts, read incrementally)

final class TokenCounter {
    private var day = Calendar.current.startOfDay(for: Date())
    private var offsets: [String: UInt64] = [:]   // real path → bytes already read
    private var seen = Set<String>()              // message id + request id
    private(set) var total: Int = 0

    func update() -> Int {
        let today = Calendar.current.startOfDay(for: Date())
        if today != day { day = today; offsets = [:]; seen = []; total = 0 }
        var roots = ClaudeAccounts.folders().map { $0.appendingPathComponent("projects") }
        roots.append(CodexAccount.root)
        var visited = Set<String>()
        for root in roots {
            guard let e = FileManager.default.enumerator(
                at: root.resolvingSymlinksInPath(), includingPropertiesForKeys: [.contentModificationDateKey]) else { continue }
            for case let url as URL in e where url.pathExtension == "jsonl" {
                let real = url.resolvingSymlinksInPath().path
                guard visited.insert(real).inserted else { continue }
                let mod = (try? url.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate) ?? .distantPast
                guard mod >= day else { continue }
                read(path: real, codex: root == CodexAccount.root)
            }
        }
        return total
    }

    private func read(path: String, codex: Bool) {
        guard let handle = FileHandle(forReadingAtPath: path) else { return }
        defer { try? handle.close() }
        let start = offsets[path] ?? 0
        try? handle.seek(toOffset: start)
        guard let data = try? handle.readToEnd(), !data.isEmpty else { return }
        // Only consume up to the last complete line.
        guard let lastNewline = data.lastIndex(of: 0x0A) else { return }
        offsets[path] = start + UInt64(lastNewline + 1)
        let chunk = data[data.startIndex...lastNewline]
        for line in chunk.split(separator: 0x0A) {
            guard let obj = try? JSONSerialization.jsonObject(with: line) as? [String: Any],
                  let ts = (obj["timestamp"] as? String).flatMap(Format.parseISO), ts >= day else { continue }
            if codex { total += codexTokens(obj) } else { total += claudeTokens(obj) }
        }
    }

    private func claudeTokens(_ obj: [String: Any]) -> Int {
        guard let msg = obj["message"] as? [String: Any], let usage = msg["usage"] as? [String: Any] else { return 0 }
        let key = "\(msg["id"] ?? "")|\(obj["requestId"] ?? "")"
        if key != "|" { guard seen.insert(key).inserted else { return 0 } }
        return ["input_tokens", "output_tokens", "cache_creation_input_tokens", "cache_read_input_tokens"]
            .reduce(0) { $0 + ((usage[$1] as? Int) ?? 0) }
    }

    private func codexTokens(_ obj: [String: Any]) -> Int {
        guard let p = obj["payload"] as? [String: Any], p["type"] as? String == "token_count",
              let info = p["info"] as? [String: Any], let last = info["last_token_usage"] as? [String: Any] else { return 0 }
        return (last["total_tokens"] as? Int) ?? 0
    }
}

// MARK: - Helpers

func readJSON(_ url: URL) -> [String: Any]? {
    guard let data = try? Data(contentsOf: url) else { return nil }
    return try? JSONSerialization.jsonObject(with: data) as? [String: Any]
}

enum Format {
    private static let iso: ISO8601DateFormatter = {
        let f = ISO8601DateFormatter(); f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]; return f
    }()
    private static let isoPlain = ISO8601DateFormatter()

    static func parseISO(_ s: String) -> Date? { iso.date(from: s) ?? isoPlain.date(from: s) }

    /// "1d 10h", "1h 15m", "12m"
    static func duration(_ t: TimeInterval) -> String {
        let m = Int(t / 60), d = m / 1440, h = (m % 1440) / 60, min = m % 60
        if d > 0 { return "\(d)d \(h)h" }
        if h > 0 { return "\(h)h \(min)m" }
        return "\(min)m"
    }

    static func ago(_ date: Date) -> String { duration(Date().timeIntervalSince(date)) + " ago" }

    /// 28.2M, 940K
    static func tokens(_ n: Int) -> String {
        switch n {
        case 1_000_000_000...: return String(format: "%.1fB", Double(n) / 1e9)
        case 1_000_000...: return String(format: "%.1fM", Double(n) / 1e6)
        case 1_000...: return String(format: "%.0fK", Double(n) / 1e3)
        default: return "\(n)"
        }
    }
}
