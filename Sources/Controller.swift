import AppKit
import IOKit.pwr_mgt
import ServiceManagement

enum Mode: String, CaseIterable, Identifiable {
    case off, auto, on
    var id: String { rawValue }
    var label: String {
        switch self {
        case .off: "Off"
        case .auto: "Auto"
        case .on: "Always"
        }
    }
    var hint: String {
        switch self {
        case .off: "Your Mac sleeps normally."
        case .auto: "Stays awake while agents are working, then lets your Mac sleep."
        case .on: "Stays awake until you change this, lid open or closed."
        }
    }
}

/// An agent as shown in the panel.
struct AgentRow: Identifiable, Equatable {
    let id: Int32
    let kind: AgentKind
    let cwd: String?
    let working: Bool
    let idleSince: Date

    var project: String {
        guard let cwd, !cwd.isEmpty else { return "Unknown folder" }
        if cwd == NSHomeDirectory() { return "~" }
        return (cwd as NSString).lastPathComponent
    }

    static func == (a: AgentRow, b: AgentRow) -> Bool {
        a.id == b.id && a.working == b.working && a.cwd == b.cwd && a.idleSince == b.idleSince
    }
}

@MainActor
final class Controller: ObservableObject {
    static let shared = Controller()
    private let defaults = UserDefaults.standard

    // Settings
    @Published var mode: Mode { didSet { defaults.set(mode.rawValue, forKey: "mode"); evaluate() } }
    @Published var graceMinutes: Int { didSet { defaults.set(graceMinutes, forKey: "graceMinutes"); evaluate() } }
    /// Stop keeping awake when on battery at or below this percentage. 0 = disabled.
    @Published var batteryFloor: Int { didSet { defaults.set(batteryFloor, forKey: "batteryFloor"); evaluate() } }
    /// Treat open-but-idle agent sessions as a reason to stay awake.
    @Published var countIdleSessions: Bool { didSet { defaults.set(countIdleSessions, forKey: "countIdle"); evaluate() } }

    // State
    @Published private(set) var agents: [AgentRow] = []
    @Published private(set) var wantsAwake = false     // what we're trying to do
    @Published private(set) var awake = false          // SleepDisabled actually set (lid-closed safe)
    @Published private(set) var helperInstalled = false
    @Published private(set) var battery: Power.Battery?
    @Published private(set) var reason = ""
    @Published private(set) var errorMessage: String?
    @Published private(set) var launchAtLogin = SMAppService.mainApp.status == .enabled

    var workingCount: Int { agents.filter(\.working).count }

    private struct Track { var cpu: Double; var netIn: Int64; var netOut: Int64; var at: Date; var lastWork: Date? }
    private var tracks: [Int32: Track] = [:]
    private var lastActivity: Date?
    private var assertion: IOPMAssertionID?
    private var timer: Timer?
    private var scanning = false

    /// How long an agent counts as "working" after its last sign of activity.
    private let workingHold: TimeInterval = 90

    private init() {
        mode = Mode(rawValue: defaults.string(forKey: "mode") ?? "") ?? .auto
        graceMinutes = defaults.object(forKey: "graceMinutes") as? Int ?? 10
        batteryFloor = defaults.object(forKey: "batteryFloor") as? Int ?? 20
        countIdleSessions = defaults.object(forKey: "countIdle") as? Bool ?? false
    }

    var menuBarSymbol: String {
        if wantsAwake { return "sun.max.fill" }
        return mode == .off ? "zzz" : "moon.stars.fill"
    }

    func start() {
        helperInstalled = Power.helperInstalled
        refresh()
        // A second quick scan so activity deltas are available right away.
        DispatchQueue.main.asyncAfter(deadline: .now() + 3) { Controller.shared.refresh() }
        timer = Timer.scheduledTimer(withTimeInterval: 10, repeats: true) { _ in
            Task { @MainActor in Controller.shared.refresh() }
        }
        NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didWakeNotification, object: nil, queue: .main
        ) { _ in Task { @MainActor in Controller.shared.refresh() } }
    }

    /// Restore normal sleep on quit so the Mac never stays stuck awake.
    func shutdown() {
        timer?.invalidate()
        if let a = assertion { Power.releaseAssertion(a); assertion = nil }
        if Power.sleepDisabled { _ = Power.setSleepDisabled(false) }
    }

    /// Scan processes off the main thread, then update state.
    func refresh() {
        guard !scanning else { return }
        scanning = true
        Task.detached(priority: .utility) {
            let snaps = AgentScanner.scan()
            let battery = Power.battery
            await MainActor.run { Controller.shared.ingest(snaps, battery: battery) }
        }
    }

    private func ingest(_ snaps: [AgentSnapshot], battery: Power.Battery?) {
        scanning = false
        self.battery = battery
        let now = Date()
        var rows: [AgentRow] = []
        var next: [Int32: Track] = [:]

        for s in snaps {
            var t = tracks[s.pid] ?? Track(cpu: s.cpu, netIn: s.netIn, netOut: s.netOut, at: now, lastWork: nil)
            let dt = max(now.timeIntervalSince(t.at), 1)
            // Idle sessions use ~1% CPU and only trickle bytes; working ones run tools,
            // burn CPU, or stream tokens from the model API.
            let busy = s.toolRunning
                || (s.cpu - t.cpu) / dt > 0.03
                || (s.netIn - t.netIn) > 4_000
                || (s.netOut - t.netOut) > 60_000
            if busy { t.lastWork = now }
            t.cpu = s.cpu; t.netIn = s.netIn; t.netOut = s.netOut; t.at = now
            next[s.pid] = t

            let working = t.lastWork.map { now.timeIntervalSince($0) < workingHold } ?? false
            rows.append(AgentRow(id: s.pid, kind: s.kind, cwd: s.cwd, working: working,
                                 idleSince: t.lastWork ?? now.addingTimeInterval(-s.elapsed)))
        }
        tracks = next
        rows.sort {
            if $0.working != $1.working { return $0.working }
            if $0.kind.name != $1.kind.name { return $0.kind.name < $1.kind.name }
            return $0.idleSince > $1.idleSince
        }
        if rows != agents { agents = rows }
        evaluate()
    }

    func evaluate() {
        let working = workingCount
        let open = agents.count
        let now = Date()
        if working > 0 || (countIdleSessions && open > 0) { lastActivity = now }

        var want: Bool
        var why: String
        switch mode {
        case .off:
            want = false; why = "Your Mac will sleep normally"
        case .on:
            want = true; why = "Awake until you turn this off"
        case .auto:
            let remaining = lastActivity.map { Double(graceMinutes * 60) - now.timeIntervalSince($0) } ?? 0
            if working > 0 {
                want = true; why = "\(working) agent\(working == 1 ? " is" : "s are") working"
            } else if countIdleSessions && open > 0 {
                want = true; why = "\(open) agent session\(open == 1 ? "" : "s") open"
            } else if remaining > 0 {
                want = true; why = "Agents idle, sleeping in \(Int(ceil(remaining / 60))) min"
            } else {
                want = false; why = open > 0 ? "All agents idle, sleep allowed" : "Waiting for agents to start"
            }
        }

        if want, batteryFloor > 0, let b = battery, !b.onAC, b.percent <= batteryFloor {
            want = false; why = "Battery at \(b.percent)%, letting your Mac sleep"
        }

        apply(want)
        wantsAwake = want
        reason = why
    }

    private func apply(_ want: Bool) {
        let wasAwake = Power.sleepDisabled
        errorMessage = nil
        if want != wasAwake {
            if !helperInstalled { helperInstalled = Power.helperInstalled }
            if helperInstalled {
                if !Power.setSleepDisabled(want) { errorMessage = "Couldn't change the sleep setting" }
            }
        }
        awake = Power.sleepDisabled

        if want, assertion == nil { assertion = Power.createAssertion() }
        if !want, let a = assertion { Power.releaseAssertion(a); assertion = nil }

        // We just re-enabled sleep while the lid is shut and no external display is attached.
        // Clamshell sleep only triggers on the lid-close event, so sleep explicitly.
        if wasAwake, !awake, Power.headless { Power.sleepNow() }
    }

    func installHelper() {
        if let err = Power.installHelper(), err != "Cancelled" { errorMessage = err }
        helperInstalled = Power.helperInstalled
        evaluate()
    }

    func uninstallHelper() {
        if let err = Power.uninstallHelper(), err != "Cancelled" { errorMessage = err }
        helperInstalled = Power.helperInstalled
        evaluate()
    }

    func setLaunchAtLogin(_ on: Bool) {
        do {
            if on { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }
        } catch {
            errorMessage = "Launch at login: \(error.localizedDescription)"
        }
        launchAtLogin = SMAppService.mainApp.status == .enabled
    }
}
