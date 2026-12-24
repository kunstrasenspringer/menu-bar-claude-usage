import Foundation

/// One rate-limit window, as reported by Claude Code.
struct Window: Codable, Equatable {
    var used: Double
    var resetsAt: Date?  // nil when the window hasn't started
    var isExpired: Bool { resetsAt.map { $0 <= Date() } ?? false }
}

struct Usage: Codable, Equatable {
    var fiveHour: Window?
    var sevenDay: Window?
    var updatedAt: Date
}

enum Store {
    static let dir = URL(fileURLWithPath: NSHomeDirectory())
        .appendingPathComponent("Library/Application Support/ClaudeUsage")
    static let file = dir.appendingPathComponent("usage.json")

    static func load() -> Usage? {
        guard let data = try? Data(contentsOf: file) else { return nil }
        return try? JSONDecoder().decode(Usage.self, from: data)
    }

    /// Several Claude Code sessions report independently, and an idle one can repeat old numbers.
    /// Usage only grows within a window, so keep the newest window and its highest value.
    static func merge(_ old: Window?, _ new: Window?) -> Window? {
        guard let old else { return new }
        guard let new else { return old }
        guard let newReset = new.resetsAt, let oldReset = old.resetsAt else { return new }
        let shift = newReset.timeIntervalSince(oldReset)
        if shift > 60 { return new }
        if shift < -60 { return old }
        return new.used >= old.used ? new : old
    }

    /// Saves an answer from Claude Code, replacing what was stored unless that is newer.
    static func replace(with usage: Usage) throws {
        try locked {
            if let old = load(), old.updatedAt > usage.updatedAt { return }
            try JSONEncoder().encode(usage).write(to: file, options: .atomic)
        }
    }

    /// Saves numbers from a status line, which may be out of date.
    static func record(fiveHour: Window?, sevenDay: Window?) throws {
        try locked {
            let old = load()
            let five = merge(old?.fiveHour, fiveHour), seven = merge(old?.sevenDay, sevenDay)
            // Only count this as an update if at least one incoming value was accepted.
            let fresh = (fiveHour != nil && five == fiveHour) || (sevenDay != nil && seven == sevenDay)
            guard fresh else { return }
            let usage = Usage(fiveHour: five, sevenDay: seven, updatedAt: Date())
            try JSONEncoder().encode(usage).write(to: file, options: .atomic)
        }
    }

    private static func locked(_ body: () throws -> Void) throws {
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let lock = open(dir.appendingPathComponent("lock").path, O_CREAT | O_RDWR, 0o600)
        if lock >= 0 { flock(lock, LOCK_EX) }
        defer { if lock >= 0 { close(lock) } }
        try body()
    }
}

/// `ClaudeUsage --statusline`: called by Claude Code with session JSON on stdin.
enum StatusLine {
    static func run() {
        let input = FileHandle.standardInput.readDataToEndOfFile()
        let root = (try? JSONSerialization.jsonObject(with: input)) as? [String: Any]
        let limits = root?["rate_limits"] as? [String: Any]

        func window(_ key: String) -> Window? {
            guard let w = limits?[key] as? [String: Any],
                  let used = (w["used_percentage"] as? NSNumber)?.doubleValue,
                  let reset = (w["resets_at"] as? NSNumber)?.doubleValue else { return nil }
            return Window(used: used, resetsAt: Date(timeIntervalSince1970: reset))
        }
        let five = window("five_hour"), seven = window("seven_day")
        if five != nil || seven != nil { try? Store.record(fiveHour: five, sevenDay: seven) }

        // This text is what Claude Code shows below its prompt.
        let usage = Store.load()
        let parts = [("5h", usage?.fiveHour), ("7d", usage?.sevenDay)].compactMap { name, w in
            w.flatMap { $0.isExpired ? nil : "\(name) \(Int($0.used.rounded()))%" }
        }
        print(parts.joined(separator: " · "))
    }
}

/// Adds or removes our status line entry in ~/.claude/settings.json.
/// Edits the text directly so the rest of the file keeps its order and formatting.
enum Connection {
    enum State { case connected, disconnected, moved, otherStatusLine, unreadable }
    struct Failure: LocalizedError { let errorDescription: String? }

    static var settings: URL {
        URL(fileURLWithPath: NSHomeDirectory())
            .appendingPathComponent(".claude/settings.json").resolvingSymlinksInPath()
    }

    static var command: String {
        let path = Bundle.main.executablePath ?? CommandLine.arguments[0]
        return "'" + path.replacingOccurrences(of: "'", with: "'\\''") + "' --statusline"
    }

    static var entry: String { entry(for: command) }

    private static func entry(for command: String) -> String {
        let object: [String: Any] = ["type": "command", "command": command]
        let data = try! JSONSerialization.data(withJSONObject: object,
                                               options: [.sortedKeys, .withoutEscapingSlashes])
        return "\n  \"statusLine\": " + String(decoding: data, as: UTF8.self)
    }

    private static func parse(_ text: String) -> [String: Any]? {
        (try? JSONSerialization.jsonObject(with: Data(text.utf8))) as? [String: Any]
    }

    /// The command written by a copy of this app at another location, if that's what is configured.
    private static func movedCommand(_ root: [String: Any]) -> String? {
        guard let old = (root["statusLine"] as? [String: Any])?["command"] as? String, old != command,
              old.hasPrefix("'/"), old.hasSuffix(".app/Contents/MacOS/ClaudeUsage' --statusline") else { return nil }
        return old
    }

    static func state() -> State {
        guard FileManager.default.fileExists(atPath: settings.path) else { return .disconnected }
        guard let text = try? String(contentsOf: settings, encoding: .utf8),
              let root = parse(text) else { return .unreadable }
        guard let line = root["statusLine"] else { return .disconnected }
        if (line as? [String: Any])?["command"] as? String == command { return .connected }
        return movedCommand(root) != nil ? .moved : .otherStatusLine
    }

    static func connect() throws {
        let exists = FileManager.default.fileExists(atPath: settings.path)
        let text = exists ? try String(contentsOf: settings, encoding: .utf8) : "{}\n"
        guard let root = parse(text), root["statusLine"] == nil, let brace = text.firstIndex(of: "{") else {
            throw Failure(errorDescription: "settings.json can't be edited safely.")
        }
        var new = text
        new.insert(contentsOf: entry + (root.isEmpty ? "\n" : ","), at: text.index(after: brace))
        try save(new, expectedKeys: Set(root.keys).union(["statusLine"]), backup: exists)
    }

    /// Points an entry left by a copy at another location to this one.
    static func reconnect() throws {
        let text = try String(contentsOf: settings, encoding: .utf8)
        guard let root = parse(text), let old = movedCommand(root),
              let range = text.range(of: entry(for: old)) else {
            throw Failure(errorDescription: "The entry was changed. Remove statusLine from settings.json by hand.")
        }
        try save(text.replacingCharacters(in: range, with: entry), expectedKeys: Set(root.keys), backup: true)
    }

    static func disconnect() throws {
        let text = try String(contentsOf: settings, encoding: .utf8)
        guard let root = parse(text),
              let range = text.range(of: entry + ",") ?? text.range(of: entry) else {
            throw Failure(errorDescription: "The entry was changed. Remove statusLine from settings.json by hand.")
        }
        try save(text.replacingCharacters(in: range, with: ""),
                 expectedKeys: Set(root.keys).subtracting(["statusLine"]), backup: true)
    }

    private static func save(_ text: String, expectedKeys: Set<String>, backup: Bool) throws {
        guard let root = parse(text), Set(root.keys) == expectedKeys else {
            throw Failure(errorDescription: "settings.json can't be edited safely.")
        }
        let fm = FileManager.default
        var mode: Any = 0o600
        if backup {
            mode = try fm.attributesOfItem(atPath: settings.path)[.posixPermissions] ?? mode
            let copy = settings.appendingPathExtension("claudeusage.bak")
            try? fm.removeItem(at: copy)
            try fm.copyItem(at: settings, to: copy)
        } else {
            try fm.createDirectory(at: settings.deletingLastPathComponent(), withIntermediateDirectories: true)
        }
        try Data(text.utf8).write(to: settings, options: .atomic)
        try fm.setAttributes([.posixPermissions: mode], ofItemAtPath: settings.path)
    }
}
