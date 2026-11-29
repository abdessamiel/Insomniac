import SwiftUI

struct InsomniacApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) var delegate
    @StateObject private var c = Controller.shared

    var body: some Scene {
        MenuBarExtra {
            PanelView().environmentObject(c)
        } label: {
            HStack(spacing: 3) {
                Image(systemName: c.menuBarSymbol)
                if c.workingCount > 0 { Text("\(c.workingCount)") }
            }
        }
        .menuBarExtraStyle(.window)
    }
}

final class AppDelegate: NSObject, NSApplicationDelegate {
    private var signals: [DispatchSourceSignal] = []

    func applicationDidFinishLaunching(_ notification: Notification) {
        // Quit cleanly (restoring sleep) on SIGTERM/SIGINT, e.g. `killall Insomniac`.
        for sig in [SIGTERM, SIGINT] {
            signal(sig, SIG_IGN)
            let s = DispatchSource.makeSignalSource(signal: sig, queue: .main)
            s.setEventHandler { NSApp.terminate(nil) }
            s.resume()
            signals.append(s)
        }
        Controller.shared.start()
    }

    func applicationWillTerminate(_ notification: Notification) {
        Controller.shared.shutdown()
    }
}

// MARK: - Panel

struct PanelView: View {
    @EnvironmentObject var c: Controller

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            StatusHeader()
            if !c.helperInstalled { SetupBanner() }

            VStack(alignment: .leading, spacing: 6) {
                Picker("Mode", selection: $c.mode) {
                    ForEach(Mode.allCases) { Text($0.label).tag($0) }
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                Text(c.mode.hint)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }

            AgentsSection()
            SettingsCard()

            if let e = c.errorMessage {
                Label(e, systemImage: "exclamationmark.triangle.fill")
                    .font(.caption)
                    .foregroundStyle(.red)
            }

            Footer()
        }
        .padding(16)
        .frame(width: 350)
        .onAppear { c.refresh() }
    }
}

struct Card<Content: View>: View {
    @ViewBuilder var content: Content
    var body: some View {
        content
            .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(Color.primary.opacity(0.05)))
            .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(Color.primary.opacity(0.06)))
    }
}

// MARK: Header

struct StatusHeader: View {
    @EnvironmentObject var c: Controller

    private var colors: [Color] {
        if c.wantsAwake { return [Color(red: 1.0, green: 0.78, blue: 0.35), Color(red: 1.0, green: 0.52, blue: 0.25)] }
        return [Color(red: 0.36, green: 0.36, blue: 0.85), Color(red: 0.55, green: 0.30, blue: 0.80)]
    }

    var body: some View {
        HStack(spacing: 12) {
            ZStack {
                Circle()
                    .fill(LinearGradient(colors: colors, startPoint: .topLeading, endPoint: .bottomTrailing))
                    .shadow(color: colors[1].opacity(0.45), radius: 8, y: 2)
                Image(systemName: c.menuBarSymbol)
                    .font(.system(size: 21, weight: .semibold))
                    .foregroundStyle(.white)
            }
            .frame(width: 46, height: 46)

            VStack(alignment: .leading, spacing: 3) {
                Text(c.wantsAwake ? "Staying awake" : "Sleep allowed")
                    .font(.system(size: 15, weight: .semibold))
                Text(c.reason)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(2)
                if c.wantsAwake {
                    Label(c.awake ? "Safe to close the lid" : "Lid must stay open (setup needed)",
                          systemImage: c.awake ? "laptopcomputer" : "exclamationmark.triangle")
                        .font(.caption2.weight(.medium))
                        .foregroundStyle(c.awake ? .green : .orange)
                }
            }
            Spacer(minLength: 0)
            if let b = c.battery { BatteryBadge(battery: b) }
        }
    }
}

struct BatteryBadge: View {
    let battery: Power.Battery
    private var symbol: String {
        if battery.onAC { return "battery.100.bolt" }
        switch battery.percent {
        case ..<13: return "battery.0"
        case ..<38: return "battery.25"
        case ..<63: return "battery.50"
        case ..<88: return "battery.75"
        default: return "battery.100"
        }
    }
    var body: some View {
        VStack(spacing: 2) {
            Image(systemName: symbol)
                .font(.system(size: 15))
                .foregroundStyle(!battery.onAC && battery.percent <= 20 ? .red : .secondary)
            Text("\(battery.percent)%").font(.caption2.monospacedDigit()).foregroundStyle(.secondary)
        }
    }
}

struct SetupBanner: View {
    @EnvironmentObject var c: Controller
    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: "lock.shield.fill")
                .font(.title2)
                .foregroundStyle(.orange)
            VStack(alignment: .leading, spacing: 2) {
                Text("One-time setup").font(.callout.weight(.semibold))
                Text("Lets Insomniac keep your Mac awake with the lid closed.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 0)
            Button("Set Up") { c.installHelper() }
                .buttonStyle(.borderedProminent)
                .tint(.orange)
                .controlSize(.small)
        }
        .padding(10)
        .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(Color.orange.opacity(0.12)))
    }
}

// MARK: Agents

struct AgentsSection: View {
    @EnvironmentObject var c: Controller

    private var summary: String {
        let w = c.workingCount, idle = c.agents.count - w
        switch (w, idle) {
        case (0, 0): return ""
        case (_, 0): return "\(w) working"
        case (0, _): return "\(idle) idle"
        default: return "\(w) working · \(idle) idle"
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text("AGENTS").font(.caption.weight(.semibold)).foregroundStyle(.secondary)
                Spacer()
                Text(summary).font(.caption).foregroundStyle(.secondary)
            }
            if c.agents.isEmpty {
                Card {
                    VStack(spacing: 6) {
                        Image(systemName: "moon.zzz.fill").font(.title2).foregroundStyle(.tertiary)
                        Text("No coding agents running").font(.callout).foregroundStyle(.secondary)
                        Text("Claude Code, Codex, Gemini, Cursor, Aider and more are detected automatically.")
                            .font(.caption2)
                            .foregroundStyle(.tertiary)
                            .multilineTextAlignment(.center)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 16)
                    .padding(.horizontal, 12)
                }
            } else {
                ScrollView {
                    VStack(spacing: 6) {
                        ForEach(c.agents) { AgentRowView(agent: $0) }
                    }
                }
                .scrollIndicators(.never)
                .frame(height: min(CGFloat(c.agents.count) * 50 - 6, 244))
            }
        }
    }
}

struct AgentRowView: View {
    let agent: AgentRow
    private var tint: Color { Color(red: agent.kind.tint.0, green: agent.kind.tint.1, blue: agent.kind.tint.2) }

    var body: some View {
        HStack(spacing: 10) {
            ZStack {
                RoundedRectangle(cornerRadius: 8, style: .continuous).fill(tint.opacity(0.18))
                Image(systemName: agent.kind.symbol)
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(tint)
            }
            .frame(width: 32, height: 32)

            VStack(alignment: .leading, spacing: 1) {
                Text(agent.kind.name).font(.system(size: 13, weight: .medium))
                Text(agent.project)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .truncationMode(.middle)
            }
            Spacer(minLength: 6)
            StatusPill(working: agent.working, idleSince: agent.idleSince)
        }
        .padding(.horizontal, 8)
        .frame(height: 44)
        .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(Color.primary.opacity(0.05)))
        .help("\(agent.cwd ?? "Unknown folder")\nPID \(agent.id)")
    }
}

struct StatusPill: View {
    let working: Bool
    let idleSince: Date

    private var idleText: String {
        let m = Int(Date().timeIntervalSince(idleSince) / 60)
        if m < 1 { return "Idle" }
        if m < 60 { return "Idle \(m)m" }
        if m < 60 * 24 { return "Idle \(m / 60)h" }
        return "Idle \(m / 1440)d"
    }

    var body: some View {
        HStack(spacing: 5) {
            if working { PulsingDot(color: .green) }
            Text(working ? "Working" : idleText)
                .font(.caption.weight(.medium))
                .monospacedDigit()
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 3)
        .foregroundStyle(working ? Color.green : Color.secondary)
        .background(Capsule().fill(working ? Color.green.opacity(0.15) : Color.primary.opacity(0.07)))
    }
}

struct PulsingDot: View {
    let color: Color
    @State private var pulse = false
    var body: some View {
        ZStack {
            Circle().fill(color.opacity(0.35)).frame(width: 12, height: 12)
                .scaleEffect(pulse ? 1 : 0.4)
                .opacity(pulse ? 0 : 1)
            Circle().fill(color).frame(width: 6, height: 6)
        }
        .frame(width: 12, height: 12)
        .onAppear {
            withAnimation(.easeOut(duration: 1.4).repeatForever(autoreverses: false)) { pulse = true }
        }
    }
}

// MARK: Settings

struct SettingsCard: View {
    @EnvironmentObject var c: Controller

    var body: some View {
        Card {
            VStack(spacing: 0) {
                SettingRow(icon: "hourglass", title: "Stay awake after agents finish") {
                    Picker("", selection: $c.graceMinutes) {
                        Text("No extra time").tag(0)
                        ForEach([5, 10, 30, 60], id: \.self) { Text("\($0) min").tag($0) }
                    }
                }
                Divider().padding(.leading, 36)
                SettingRow(icon: "battery.25", title: "Let Mac sleep on low battery") {
                    Picker("", selection: $c.batteryFloor) {
                        Text("Never").tag(0)
                        ForEach([10, 20, 30, 50], id: \.self) { Text("At \($0)%").tag($0) }
                    }
                }
                Divider().padding(.leading, 36)
                SettingRow(icon: "rectangle.stack", title: "Count idle sessions as active") {
                    Toggle("", isOn: $c.countIdleSessions)
                }
                Divider().padding(.leading, 36)
                SettingRow(icon: "power", title: "Launch at login") {
                    Toggle("", isOn: Binding(get: { c.launchAtLogin }, set: { c.setLaunchAtLogin($0) }))
                }
            }
            .padding(.vertical, 4)
        }
    }
}

struct SettingRow<Control: View>: View {
    let icon: String
    let title: String
    @ViewBuilder var control: Control

    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: icon)
                .font(.system(size: 13))
                .foregroundStyle(.secondary)
                .frame(width: 18)
            Text(title).font(.system(size: 12.5))
            Spacer(minLength: 8)
            control
                .labelsHidden()
                .toggleStyle(.switch)
                .controlSize(.mini)
                .pickerStyle(.menu)
                .fixedSize()
        }
        .padding(.horizontal, 10)
        .frame(minHeight: 34)
    }
}

// MARK: Footer

struct Footer: View {
    @EnvironmentObject var c: Controller

    var body: some View {
        HStack {
            Menu {
                if c.helperInstalled {
                    Button("Remove Sleep Helper…") { c.uninstallHelper() }
                } else {
                    Button("Install Sleep Helper…") { c.installHelper() }
                }
            } label: {
                Image(systemName: "ellipsis.circle")
            }
            .menuStyle(.borderlessButton)
            .menuIndicator(.hidden)
            .fixedSize()

            Text("Insomniac \(Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "")")
                .font(.caption2)
                .foregroundStyle(.tertiary)
            Spacer()
            Button("Quit") { NSApp.terminate(nil) }
                .keyboardShortcut("q")
                .controlSize(.small)
        }
    }
}
