import AppKit
import IOKit
import IOKit.ps
import IOKit.pwr_mgt

/// Runs a command and returns its exit status and stdout. Never blocks on stdin.
@discardableResult
func run(_ path: String, _ args: [String]) -> (status: Int32, out: String) {
    let p = Process()
    p.executableURL = URL(fileURLWithPath: path)
    p.arguments = args
    let pipe = Pipe()
    p.standardOutput = pipe
    p.standardError = FileHandle.nullDevice
    p.standardInput = FileHandle.nullDevice
    do { try p.run() } catch { return (-1, "") }
    let data = pipe.fileHandleForReading.readDataToEndOfFile()
    p.waitUntilExit()
    return (p.terminationStatus, String(decoding: data, as: UTF8.self))
}

enum Power {
    static let pmset = "/usr/bin/pmset"
    static let sudo = "/usr/bin/sudo"
    static let sudoersPath = "/etc/sudoers.d/insomniac"

    // MARK: Lid-closed sleep (pmset disablesleep)

    /// True when the system-wide `SleepDisabled` flag is set (lid close won't sleep the Mac).
    static var sleepDisabled: Bool {
        for line in run(pmset, ["-g"]).out.split(separator: "\n") {
            let parts = line.split(whereSeparator: { $0 == " " || $0 == "\t" })
            if parts.count >= 2, parts[0] == "SleepDisabled" { return parts[1] == "1" }
        }
        return false
    }

    /// Flips `SleepDisabled` via the passwordless sudoers rule. Returns false if not permitted.
    static func setSleepDisabled(_ on: Bool) -> Bool {
        run(sudo, ["-n", pmset, "-a", "disablesleep", on ? "1" : "0"]).status == 0
    }

    /// Whether the sudoers rule is installed and lets us run pmset without a password.
    static var helperInstalled: Bool {
        run(sudo, ["-n", "-l", pmset, "-a", "disablesleep", "1"]).status == 0
    }

    /// Installs a sudoers rule allowing *only* `pmset -a disablesleep 0|1` without a password.
    /// Returns an error message, or nil on success.
    static func installHelper() -> String? {
        let rule = "\(NSUserName()) ALL=(root) NOPASSWD: \(pmset) -a disablesleep 0, \(pmset) -a disablesleep 1\n"
        let tmp = FileManager.default.temporaryDirectory.appendingPathComponent("insomniac.sudoers")
        do { try rule.write(to: tmp, atomically: true, encoding: .utf8) } catch { return error.localizedDescription }
        defer { try? FileManager.default.removeItem(at: tmp) }
        return runAsAdmin(
            "/usr/sbin/visudo -cf '\(tmp.path)' && /usr/bin/install -m 0440 -o root -g wheel '\(tmp.path)' \(sudoersPath)",
            prompt: "Insomniac needs your password once so it can keep your Mac awake with the lid closed."
        )
    }

    static func uninstallHelper() -> String? {
        runAsAdmin("\(pmset) -a disablesleep 0; /bin/rm -f \(sudoersPath)",
                   prompt: "Insomniac is removing its sleep permission.")
    }

    private static func runAsAdmin(_ cmd: String, prompt: String) -> String? {
        func esc(_ s: String) -> String {
            s.replacingOccurrences(of: "\\", with: "\\\\").replacingOccurrences(of: "\"", with: "\\\"")
        }
        let source = "do shell script \"\(esc(cmd))\" with prompt \"\(esc(prompt))\" with administrator privileges"
        var err: NSDictionary?
        NSAppleScript(source: source)?.executeAndReturnError(&err)
        guard let err else { return nil }
        if (err[NSAppleScript.errorNumber] as? Int) == -128 { return "Cancelled" }
        return err[NSAppleScript.errorMessage] as? String ?? "Admin command failed"
    }

    /// Put the Mac to sleep right now (no root needed).
    static func sleepNow() { run(pmset, ["sleepnow"]) }

    // MARK: Lid / display state

    static var lidClosed: Bool {
        let root = IOServiceGetMatchingService(kIOMainPortDefault, IOServiceMatching("IOPMrootDomain"))
        guard root != 0 else { return false }
        defer { IOObjectRelease(root) }
        let v = IORegistryEntryCreateCFProperty(root, "AppleClamshellState" as CFString, kCFAllocatorDefault, 0)
        return (v?.takeRetainedValue() as? Bool) ?? false
    }

    /// Lid closed and no external display: nobody is using this Mac interactively.
    static var headless: Bool { lidClosed && NSScreen.screens.isEmpty }

    // MARK: Battery

    struct Battery: Sendable { let percent: Int; let onAC: Bool }

    static var battery: Battery? {
        guard let info = IOPSCopyPowerSourcesInfo()?.takeRetainedValue(),
              let list = IOPSCopyPowerSourcesList(info)?.takeRetainedValue() as? [CFTypeRef] else { return nil }
        for src in list {
            guard let d = IOPSGetPowerSourceDescription(info, src)?.takeUnretainedValue() as? [String: Any],
                  d[kIOPSTypeKey] as? String == kIOPSInternalBatteryType,
                  let cur = d[kIOPSCurrentCapacityKey] as? Int,
                  let max = d[kIOPSMaxCapacityKey] as? Int, max > 0 else { continue }
            let onAC = (d[kIOPSPowerSourceStateKey] as? String) == kIOPSACPowerValue
            return Battery(percent: cur * 100 / max, onAC: onAC)
        }
        return nil
    }

    // MARK: Idle-sleep assertion (belt and braces while lid is open)

    static func createAssertion() -> IOPMAssertionID? {
        var id: IOPMAssertionID = 0
        let r = IOPMAssertionCreateWithName(
            kIOPMAssertionTypePreventUserIdleSystemSleep as CFString,
            IOPMAssertionLevel(kIOPMAssertionLevelOn),
            "Insomniac: keeping coding agents running" as CFString,
            &id)
        return r == kIOReturnSuccess ? id : nil
    }

    static func releaseAssertion(_ id: IOPMAssertionID) { IOPMAssertionRelease(id) }
}
