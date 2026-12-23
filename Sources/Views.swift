import ServiceManagement
import SwiftUI

@MainActor
final class Model: ObservableObject {
    @Published var usage: Usage?
    @Published var connection = Connection.State.disconnected
    @Published var launchAtLogin = false
    @Published var error: String?
    private var timer: Timer?

    init() {
        refresh()
        let timer = Timer(timeInterval: 5, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.refresh() }
        }
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
    }

    func refresh() {
        usage = Store.load()
        connection = Connection.state()
        launchAtLogin = SMAppService.mainApp.status == .enabled
    }

    func perform(_ action: () throws -> Void) {
        error = nil
        do { try action() } catch { self.error = error.localizedDescription }
        refresh()
    }

    func setLaunchAtLogin(_ on: Bool) {
        perform { on ? try SMAppService.mainApp.register() : try SMAppService.mainApp.unregister() }
    }
}

func percent(_ window: Window?) -> String {
    guard let window, !window.isExpired else { return "–" }
    return "\(Int(window.used.rounded()))%"
}

struct WindowRow: View {
    let title: String
    let window: Window?

    private var fraction: Double {
        guard let window, !window.isExpired else { return 0 }
        return min(max(window.used / 100, 0), 1)
    }
    private var color: Color { fraction >= 0.9 ? .red : fraction >= 0.7 ? .orange : .accentColor }
    private var detail: String {
        guard let window else { return "No data yet" }
        if window.isExpired { return "Window has reset. Waiting for new data." }
        let left = Duration.seconds(window.resetsAt.timeIntervalSinceNow)
            .formatted(.units(allowed: [.days, .hours, .minutes], width: .abbreviated, maximumUnitCount: 2))
        let at = window.resetsAt.formatted(.dateTime.weekday(.abbreviated).hour().minute())
        return "Resets in \(left) (\(at))"
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            HStack {
                Text(title).fontWeight(.medium)
                Spacer()
                Text(percent(window)).monospacedDigit()
            }
            GeometryReader { geo in
                ZStack(alignment: .leading) {
                    Capsule().fill(.primary.opacity(0.12))
                    Capsule().fill(color).frame(width: geo.size.width * fraction)
                }
            }
            .frame(height: 6)
            Text(detail).font(.caption).foregroundStyle(.secondary)
        }
        .accessibilityElement(children: .combine)
    }
}

struct Panel: View {
    @ObservedObject var model: Model
    @AppStorage("showWeekly") private var showWeekly = false

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            WindowRow(title: "5-hour limit", window: model.usage?.fiveHour)
            WindowRow(title: "Weekly limit", window: model.usage?.sevenDay)
            status.font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            if let error = model.error {
                Text(error).font(.caption).foregroundStyle(.red).fixedSize(horizontal: false, vertical: true)
            }
            if model.connection == .disconnected {
                Button("Connect to Claude Code") { model.perform(Connection.connect) }
                    .buttonStyle(.borderedProminent)
            }
            if model.connection == .moved {
                Button("Reconnect") { model.perform(Connection.reconnect) }
                    .buttonStyle(.borderedProminent)
            }
            Divider()
            Toggle("Show weekly in menu bar", isOn: $showWeekly)
            Toggle("Launch at login", isOn: Binding(
                get: { model.launchAtLogin }, set: { model.setLaunchAtLogin($0) }))
            HStack {
                Menu("More") {
                    Button("Clear saved data") { Store.clear(); model.refresh() }
                    if model.connection == .connected {
                        Button("Disconnect from Claude Code") { model.perform(Connection.disconnect) }
                    }
                }
                .fixedSize()
                Spacer()
                Button("Quit") { NSApp.terminate(nil) }
            }
        }
        .toggleStyle(.checkbox)
        .padding(16)
        .frame(width: 280)
        .onAppear { model.refresh() }
    }

    @ViewBuilder private var status: some View {
        switch model.connection {
        case .disconnected:
            Text("Connecting adds a status line to ~/.claude/settings.json, which sends your usage here.")
        case .moved:
            Text("Claude Code is connected to a copy of this app in another location. Reconnect to use this one.")
        case .otherStatusLine:
            Text("settings.json already has a different status line, so this app can't connect.")
        case .unreadable:
            Text("~/.claude/settings.json couldn't be read.")
        case .connected:
            if let date = model.usage?.updatedAt {
                Text("Updated \(date.formatted(.relative(presentation: .named)))")
            } else {
                Text("Connected. Usage appears after the next reply in Claude Code.")
            }
        }
    }
}

struct ClaudeUsageApp: App {
    @StateObject private var model = Model()
    @AppStorage("showWeekly") private var showWeekly = false

    var body: some Scene {
        MenuBarExtra {
            Panel(model: model)
        } label: {
            Image(systemName: "gauge.with.dots.needle.50percent")
                .accessibilityLabel("Claude usage")
            Text(percent(model.usage?.fiveHour) + (showWeekly ? " · " + percent(model.usage?.sevenDay) : ""))
        }
        .menuBarExtraStyle(.window)
    }
}
