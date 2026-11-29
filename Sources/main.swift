import Foundation

// `Insomniac --status` prints what the app sees without starting the UI (handy for debugging).
if CommandLine.arguments.contains("--status") {
    let b = Power.battery
    print("""
    SleepDisabled (lid)   : \(Power.sleepDisabled)
    Helper installed      : \(Power.helperInstalled)
    Lid closed            : \(Power.lidClosed)
    Battery               : \(b.map { "\($0.percent)%\($0.onAC ? " on AC" : " on battery")" } ?? "n/a")
    """)
    let first = AgentScanner.scan()
    Thread.sleep(forTimeInterval: 5)
    let second = Dictionary(AgentScanner.scan().map { ($0.pid, $0) }, uniquingKeysWith: { a, _ in a })
    print("Agents (\(first.count)), activity over 5s:")
    for a in first.sorted(by: { $0.pid < $1.pid }) {
        let b = second[a.pid]
        let cpu = (b?.cpu ?? a.cpu) - a.cpu
        let rx = (b?.netIn ?? a.netIn) - a.netIn
        let tx = (b?.netOut ?? a.netOut) - a.netOut
        let tool = b?.toolRunning ?? a.toolRunning
        let working = tool || cpu / 5 > 0.03 || rx > 4_000 || tx > 60_000
        print(String(format: "  %-12@ pid %-6d %-8@ cpu %.2fs  rx %6lldB  tx %6lldB  tool %@  %@",
                     a.kind.name as NSString, a.pid, working ? "WORKING" : "idle",
                     cpu, rx, tx, tool ? "yes" : "no", ((a.cwd ?? "?") as NSString).lastPathComponent as NSString))
    }
    exit(0)
}

InsomniacApp.main()
