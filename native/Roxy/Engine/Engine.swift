import SwiftUI

enum Engine {
    static var javaHome: String { Bundle.main.bundlePath + "/lib" }
    /// Same class path for every call: the JVM is created once per process.
    static var classPath: String? {
        guard let hello = Bundle.main.path(forResource: "hello", ofType: "jar"),
              let sw = Bundle.main.path(forResource: "suwayomi-server", ofType: "jar") else { return nil }
        return hello + ":" + sw
    }

    private static func call(_ cls: String, _ method: String) async -> String {
        await withCheckedContinuation { c in
            DispatchQueue.global(qos: .userInitiated).async {
                guard let cp = classPath else { c.resume(returning: "jars missing in bundle"); return }
                c.resume(returning: JVMBridge.callStaticString(cls, method: method, javaHome: javaHome, classPath: cp))
            }
        }
    }

    static func selfTest() async -> String { await call("Hello", "run") }
    static func startServer() async -> String { await call("RoxyLauncher", "startServer") }

    /// GET http://127.0.0.1:4567/api/v1/settings/about  -> short text or nil if not up yet
    static func serverAbout() async -> String? {
        guard let url = URL(string: "http://127.0.0.1:4567/api/v1/settings/about") else { return nil }
        var req = URLRequest(url: url); req.timeoutInterval = 3
        guard let (data, resp) = try? await URLSession.shared.data(for: req),
              (resp as? HTTPURLResponse)?.statusCode == 200 else { return nil }
        return String(data: data, encoding: .utf8)
    }

    /// GraphQL: list installed sources (empty until an extension repo/extension is added).
    static func sourcesQuery() async -> String {
        guard let url = URL(string: "http://127.0.0.1:4567/api/graphql") else { return "bad url" }
        var req = URLRequest(url: url); req.httpMethod = "POST"; req.timeoutInterval = 20
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.httpBody = #"{"query":"{ sources { totalCount nodes { id name lang } } }"}"#.data(using: .utf8)
        guard let (data, _) = try? await URLSession.shared.data(for: req) else { return "no response" }
        return String(data: data, encoding: .utf8) ?? "?"
    }
}

struct EngineTestCard: View {
    @State private var out = ""
    @State private var log = JVMBridge.lastLog()
    @State private var busy = false
    @State private var serverStatus = ""

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Button { run { await Engine.selfTest() } } label: { row("1. JVM self-test") }
            Button { startServer() } label: { row("2. Start Suwayomi server") }
            Button { run { await Engine.sourcesQuery() } } label: { row("3. Query sources (GraphQL)") }
            Button { refreshLog() } label: { row("Refresh log") }
            if !serverStatus.isEmpty { Text(serverStatus).font(.caption.weight(.semibold)) }
            if !out.isEmpty { Text(out).font(.caption.monospaced()).foregroundStyle(.secondary).textSelection(.enabled) }
            if !log.isEmpty {
                Text("Last JVM/server log:").font(.caption.weight(.semibold))
                Text(log).font(.system(size: 9, design: .monospaced)).foregroundStyle(.secondary).textSelection(.enabled)
                Button("Clear log") { JVMBridge.clearLog(); log = "" }.font(.caption)
            }
        }
        .buttonStyle(.plain)
        .padding(16)
        .glassEffect(.regular, in: RoundedRectangle(cornerRadius: 22))
    }

    private func row(_ t: String) -> some View {
        HStack { Text(t).font(.system(size: 15, weight: .medium)); Spacer(); if busy { ProgressView() } }
    }
    private func refreshLog() { log = JVMBridge.lastLog() }
    private func run(_ f: @escaping () async -> String) {
        busy = true
        Task { out = await f(); busy = false; refreshLog() }
    }
    private func startServer() {
        busy = true; serverStatus = "starting JVM…"
        Task {
            out = await Engine.startServer(); refreshLog()
            let t0 = Date()
            for _ in 0..<150 {           // wait up to ~5 min (interpreter-only JVM is slow)
                if let about = await Engine.serverAbout() {
                    serverStatus = "SERVER UP after \(Int(Date().timeIntervalSince(t0)))s"
                    out = about; busy = false; refreshLog(); return
                }
                serverStatus = "waiting for server… \(Int(Date().timeIntervalSince(t0)))s"
                if Int(Date().timeIntervalSince(t0)) % 10 == 0 { refreshLog() }
                try? await Task.sleep(nanoseconds: 2_000_000_000)
            }
            serverStatus = "server did not respond in 5 min"; busy = false; refreshLog()
        }
    }
}
