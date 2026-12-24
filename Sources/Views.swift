import ServiceManagement
import SwiftUI

@MainActor
final class Model: ObservableObject {
    @Published var usage: Usage?
    @Published var connection = Connection.State.disconnected
    @Published var launchAtLogin = false
    @Published var error: String?
    @Published var fetchError: String?
    private var timer: Timer?
    private var fetching = false
    private var lastFetch = Date.distantPast

    init(fetches: Bool = true) {
        refresh()
        guard fetches else { return }
        fetch()
        let timer = Timer(timeInterval: 5, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.tick() }
        }
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
    }

    private func tick() {
        refresh()
        // Ask again sooner after a failure or once a window has reset.
        let expired = usage?.fiveHour?.isExpired == true || usage?.sevenDay?.isExpired == true
        fetch(ifOlderThan: fetchError != nil || expired ? 120 : 300)
    }

    func fetch(ifOlderThan age: TimeInterval = 0) {
        guard !fetching, abs(lastFetch.timeIntervalSinceNow) >= age else { return }
        fetching = true
        lastFetch = Date()
        Task {
            let result = await Task.detached { Result { try Store.replace(with: Fetcher.fetch()) } }.value
            if case .failure(let error) = result { fetchError = error.localizedDescription } else { fetchError = nil }
            fetching = false
            refresh()
        }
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
        guard let resetsAt = window.resetsAt else { return "Not started" }
        let left = Duration.seconds(resetsAt.timeIntervalSinceNow)
            .formatted(.units(allowed: [.days, .hours, .minutes], width: .abbreviated, maximumUnitCount: 2))
        let at = resetsAt.formatted(.dateTime.weekday(.abbreviated).hour().minute())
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
            Divider()
            Toggle("Show weekly in menu bar", isOn: $showWeekly)
            Toggle("Launch at login", isOn: Binding(
                get: { model.launchAtLogin }, set: { model.setLaunchAtLogin($0) }))
            HStack {
                Menu("More") {
                    Button("Refresh now") { model.fetch() }
                    Divider()
                    switch model.connection {
                    case .connected:
                        Button("Remove status line from Claude Code") { model.perform(Connection.disconnect) }
                    case .disconnected:
                        Button("Add status line to Claude Code") { model.perform(Connection.connect) }
                    case .moved:
                        Button("Reconnect status line") { model.perform(Connection.reconnect) }
                    case .otherStatusLine:
                        Text("Claude Code uses another status line")
                    case .unreadable:
                        Text("Claude Code settings can't be read")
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
        .onAppear {
            model.refresh()
            model.fetch(ifOlderThan: 60)
        }
    }

    @ViewBuilder private var status: some View {
        if let problem = model.fetchError { Text(problem) }
        if let date = model.usage?.updatedAt {
            Text("Updated \(date.formatted(.relative(presentation: .named)))")
        } else if model.fetchError == nil {
            Text("Getting your usage…")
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
