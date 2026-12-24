import Foundation

/// Asks the installed Claude Code for the account's current limits, using its own login.
/// This sends no prompt, so it uses no tokens. The request isn't a documented interface.
enum Fetcher {
    struct Failure: LocalizedError { let errorDescription: String? }

    static func findClaude() -> String? {
        let home = NSHomeDirectory()
        return ["\(home)/.local/bin/claude", "/opt/homebrew/bin/claude", "/usr/local/bin/claude",
                "\(home)/.claude/local/claude"]
            .first { FileManager.default.isExecutableFile(atPath: $0) }
    }

    /// Blocks until Claude Code answers. Call it off the main thread.
    static func fetch(timeout: TimeInterval = 30) throws -> Usage {
        guard let claude = findClaude() else {
            throw Failure(errorDescription: "Claude Code wasn't found. Install it and log in.")
        }
        try FileManager.default.createDirectory(at: Store.dir, withIntermediateDirectories: true)
        signal(SIGPIPE, SIG_IGN)  // Claude Code may exit before reading the request.

        let process = Process(), input = Pipe(), output = Pipe()
        process.executableURL = URL(fileURLWithPath: claude)
        process.arguments = ["-p", "--safe-mode", "--no-session-persistence", "--verbose",
                             "--input-format", "stream-json", "--output-format", "stream-json"]
        process.currentDirectoryURL = Store.dir
        var env = ProcessInfo.processInfo.environment
        env["PATH"] = (claude as NSString).deletingLastPathComponent
            + ":/opt/homebrew/bin:/usr/local/bin:/usr/bin:/bin:/usr/sbin:/sbin"
        process.environment = env
        process.standardInput = input
        process.standardOutput = output
        process.standardError = FileHandle.nullDevice
        try process.run()

        let watchdog = DispatchWorkItem { process.terminate() }
        DispatchQueue.global().asyncAfter(deadline: .now() + timeout, execute: watchdog)
        defer {
            watchdog.cancel()
            try? input.fileHandleForWriting.close()
            if process.isRunning { process.terminate() }
            process.waitUntilExit()
        }

        let request = #"{"type":"control_request","request_id":"usage","request":{"subtype":"get_usage"}}"# + "\n"
        try? input.fileHandleForWriting.write(contentsOf: Data(request.utf8))

        var buffer = Data()
        while true {
            let chunk = output.fileHandleForReading.availableData
            if chunk.isEmpty { throw Failure(errorDescription: "Claude Code didn't report your usage.") }
            buffer.append(chunk)
            while let newline = buffer.firstIndex(of: 10) {
                let line = Data(buffer[..<newline])
                buffer = Data(buffer[(newline + 1)...])
                if var usage = try parse(line) {
                    // The fetch time is only written after the answer, so let Claude Code finish first.
                    try? input.fileHandleForWriting.close()
                    let deadline = Date() + 5
                    while process.isRunning, Date() < deadline { usleep(50_000) }
                    usage.updatedAt = savedAt() ?? usage.updatedAt
                    return usage
                }
            }
        }
    }

    /// When it can't reach the server, Claude Code answers with saved numbers and doesn't say so.
    /// It keeps the time it last fetched them in ~/.claude.json.
    private static func savedAt() -> Date? {
        let file = URL(fileURLWithPath: NSHomeDirectory()).appendingPathComponent(".claude.json")
        guard let data = try? Data(contentsOf: file),
              let root = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any],
              let saved = root["cachedUsageUtilization"] as? [String: Any],
              let ms = (saved["fetchedAtMs"] as? NSNumber)?.doubleValue else { return nil }
        return min(Date(timeIntervalSince1970: ms / 1000), Date())
    }

    /// Returns nil for lines that aren't the answer to our request.
    static func parse(_ line: Data) throws -> Usage? {
        guard let message = (try? JSONSerialization.jsonObject(with: line)) as? [String: Any],
              message["type"] as? String == "control_response",
              let response = message["response"] as? [String: Any],
              response["request_id"] as? String == "usage" else { return nil }
        guard response["subtype"] as? String == "success",
              let body = response["response"] as? [String: Any] else {
            throw Failure(errorDescription: "This version of Claude Code can't report your usage.")
        }
        guard let limits = body["rate_limits"] as? [String: Any] else {
            throw Failure(errorDescription: "No limits available. Check your connection, and that Claude Code is logged in with a subscription.")
        }
        func window(_ key: String) -> Window? {
            guard let w = limits[key] as? [String: Any],
                  let used = (w["utilization"] as? NSNumber)?.doubleValue else { return nil }
            return Window(used: used, resetsAt: (w["resets_at"] as? String).flatMap(date))
        }
        let usage = Usage(fiveHour: window("five_hour"), sevenDay: window("seven_day"), updatedAt: Date())
        guard usage.fiveHour != nil || usage.sevenDay != nil else {
            throw Failure(errorDescription: "Claude Code reported no limits for this account.")
        }
        return usage
    }

    private static func date(_ text: String) -> Date? {
        let formatter = ISO8601DateFormatter()
        if let date = formatter.date(from: text) { return date }
        formatter.formatOptions.insert(.withFractionalSeconds)
        return formatter.date(from: text)
    }
}
