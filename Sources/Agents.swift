import Foundation
import Darwin

/// A known AI coding agent and how to recognise its process.
struct AgentKind: Sendable, Hashable {
    let name: String
    let symbol: String                 // SF Symbol
    let binaries: Set<String>          // executable basenames
    let packages: [String]             // npm/pip package paths seen in args (node/python launches)
    let tint: (Double, Double, Double) // RGB 0...1

    static func == (a: AgentKind, b: AgentKind) -> Bool { a.name == b.name }
    func hash(into h: inout Hasher) { h.combine(name) }
}

enum AgentCatalog {
    static let kinds: [AgentKind] = [
        .init(name: "Claude Code", symbol: "sparkle", binaries: ["claude"],
              packages: ["@anthropic-ai/claude-code"], tint: (0.85, 0.47, 0.34)),
        .init(name: "Codex", symbol: "chevron.left.forwardslash.chevron.right", binaries: ["codex"],
              packages: ["@openai/codex"], tint: (0.16, 0.70, 0.60)),
        .init(name: "Gemini CLI", symbol: "diamond.fill", binaries: ["gemini"],
              packages: ["@google/gemini-cli"], tint: (0.29, 0.52, 0.96)),
        .init(name: "Cursor Agent", symbol: "cursorarrow.rays", binaries: ["cursor-agent"],
              packages: [], tint: (0.55, 0.57, 0.64)),
        .init(name: "Copilot CLI", symbol: "airplane", binaries: ["copilot"],
              packages: ["@github/copilot"], tint: (0.62, 0.42, 0.94)),
        .init(name: "Aider", symbol: "wrench.and.screwdriver.fill", binaries: ["aider"],
              packages: ["aider-chat", "/aider/"], tint: (0.30, 0.74, 0.36)),
        .init(name: "OpenCode", symbol: "terminal.fill", binaries: ["opencode"],
              packages: ["opencode-ai"], tint: (0.50, 0.52, 0.58)),
        .init(name: "Amp", symbol: "bolt.fill", binaries: ["amp"],
              packages: ["@sourcegraph/amp"], tint: (0.95, 0.36, 0.36)),
        .init(name: "Qwen Code", symbol: "q.circle.fill", binaries: ["qwen"],
              packages: ["@qwen-code/qwen-code"], tint: (0.42, 0.36, 0.95)),
        .init(name: "Goose", symbol: "bird.fill", binaries: ["goose"],
              packages: [], tint: (0.35, 0.35, 0.38)),
        .init(name: "Crush", symbol: "heart.fill", binaries: ["crush"],
              packages: [], tint: (0.92, 0.36, 0.62)),
        .init(name: "Droid", symbol: "cpu.fill", binaries: ["droid"],
              packages: [], tint: (0.95, 0.58, 0.20)),
        .init(name: "Kimi CLI", symbol: "k.circle.fill", binaries: ["kimi"],
              packages: [], tint: (0.20, 0.55, 0.85)),
    ]

    private static let interpreters: Set<String> = ["node", "bun", "deno", "python", "python3", "uv", "uvx", "npx", "pnpm", "ruby"]

    static func kind(forArgs args: String) -> AgentKind? {
        let tokens = args.split(separator: " ", maxSplits: 2, omittingEmptySubsequences: true)
            .map { ($0 as NSString).lastPathComponent }
        guard let first = tokens.first else { return nil }
        let viaInterpreter = interpreters.contains(first) || first.hasPrefix("python3.")
        let exe = viaInterpreter ? (tokens.count > 1 ? tokens[1] : "") : first
        if let k = kinds.first(where: { $0.binaries.contains(exe) }) { return k }
        if viaInterpreter {
            return kinds.first { k in k.packages.contains { args.contains($0) } }
        }
        return nil
    }
}

/// One scan of a running agent, including everything it spawned.
struct AgentSnapshot: Sendable {
    let pid: Int32
    let kind: AgentKind
    let cwd: String?
    let cpu: Double       // cumulative CPU seconds of the whole process tree
    let netIn: Int64      // cumulative bytes received by the tree
    let netOut: Int64
    let toolRunning: Bool // a shell spawned by the agent is running (tool call in progress)
    let elapsed: Double   // seconds since the agent started
}

enum AgentScanner {
    private struct Proc { let pid: Int32; let ppid: Int32; let cpu: Double; let elapsed: Double; let args: String; let exe: String }
    private static let shells: Set<String> = ["sh", "bash", "zsh", "fish", "dash", "nu"]

    static func scan() -> [AgentSnapshot] {
        let procs = listProcesses()
        var byPid: [Int32: Proc] = [:]
        var children: [Int32: [Int32]] = [:]
        var kinds: [Int32: AgentKind] = [:]
        for p in procs {
            byPid[p.pid] = p
            children[p.ppid, default: []].append(p.pid)
            if let k = AgentCatalog.kind(forArgs: p.args) { kinds[p.pid] = k }
        }

        // Only top-level agents: an agent spawned by another agent belongs to its parent's tree.
        let tops = kinds.keys.filter { pid in
            var cur = byPid[pid]?.ppid ?? 0
            for _ in 0..<64 where cur > 1 {
                if kinds[cur] != nil { return false }
                cur = byPid[cur]?.ppid ?? 0
            }
            return true
        }

        let net = networkBytes()
        return tops.compactMap { pid -> AgentSnapshot? in
            guard let root = byPid[pid], let kind = kinds[pid] else { return nil }
            var cpu = 0.0, nin: Int64 = 0, nout: Int64 = 0, tool = false
            var stack = [pid]
            while let cur = stack.popLast() {
                guard let q = byPid[cur] else { continue }
                cpu += q.cpu
                if let n = net[cur] { nin += n.in; nout += n.out }
                // A shell started after the agent launched (not an MCP server spawned at startup)
                // and younger than 30 min means a tool call is running right now.
                if cur != pid, shells.contains(q.exe), q.elapsed < root.elapsed - 15, q.elapsed < 1800 {
                    tool = true
                }
                stack += children[cur] ?? []
            }
            return AgentSnapshot(pid: pid, kind: kind, cwd: workingDirectory(of: pid), cpu: cpu,
                                 netIn: nin, netOut: nout, toolRunning: tool, elapsed: root.elapsed)
        }
    }

    // MARK: - Helpers

    private static func listProcesses() -> [Proc] {
        run("/bin/ps", ["-Ao", "pid=,ppid=,time=,etime=,args="]).out.split(separator: "\n").compactMap { line in
            let f = line.split(separator: " ", maxSplits: 4, omittingEmptySubsequences: true)
            guard f.count == 5, let pid = Int32(f[0]), let ppid = Int32(f[1]) else { return nil }
            let args = String(f[4])
            let exe = (String(args.split(separator: " ", maxSplits: 1).first ?? "") as NSString).lastPathComponent
            return Proc(pid: pid, ppid: ppid, cpu: seconds(f[2]), elapsed: seconds(f[3]), args: args, exe: exe)
        }
    }

    /// Parses ps durations like "0:39.10", "26:45", "02-04:42:13".
    static func seconds(_ s: Substring) -> Double {
        var days = 0.0
        var rest = s
        if let dash = s.firstIndex(of: "-") {
            days = Double(s[..<dash]) ?? 0
            rest = s[s.index(after: dash)...]
        }
        var total = 0.0
        for part in rest.split(separator: ":") { total = total * 60 + (Double(part) ?? 0) }
        return days * 86400 + total
    }

    /// Cumulative network bytes per process, from nettop (no root needed for your own processes).
    private static func networkBytes() -> [Int32: (in: Int64, out: Int64)] {
        var result: [Int32: (in: Int64, out: Int64)] = [:]
        let out = run("/usr/bin/nettop", ["-P", "-L", "1", "-x", "-n", "-J", "bytes_in,bytes_out"]).out
        for line in out.split(separator: "\n") {
            let f = line.split(separator: ",", omittingEmptySubsequences: false)
            guard f.count >= 3, let dot = f[0].lastIndex(of: "."),
                  let pid = Int32(f[0][f[0].index(after: dot)...]),
                  let bin = Int64(f[1]), let bout = Int64(f[2]) else { continue }
            result[pid] = (bin, bout)
        }
        return result
    }

    private static func workingDirectory(of pid: Int32) -> String? {
        var info = proc_vnodepathinfo()
        let size = Int32(MemoryLayout<proc_vnodepathinfo>.size)
        guard proc_pidinfo(pid, PROC_PIDVNODEPATHINFO, 0, &info, size) == size else { return nil }
        return withUnsafePointer(to: &info.pvi_cdir.vip_path) {
            $0.withMemoryRebound(to: CChar.self, capacity: Int(MAXPATHLEN)) { String(cString: $0) }
        }
    }
}
