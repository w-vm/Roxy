import SwiftUI

let debugFlagPath: String = (NSSearchPathForDirectoriesInDomains(.documentDirectory, .userDomainMask, true).first ?? "") + "/debug-logs"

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
    static func netTest() async -> String { await call("RoxyLauncher", "netTest") }

    /// GET http://127.0.0.1:4567/api/v1/settings/about  -> short text or nil if not up yet
    static func serverAbout() async -> String? {
        guard let url = URL(string: "http://127.0.0.1:4567/api/v1/settings/about") else { return nil }
        var req = URLRequest(url: url); req.timeoutInterval = 3
        guard let (data, resp) = try? await URLSession.shared.data(for: req),
              (resp as? HTTPURLResponse)?.statusCode == 200 else { return nil }
        return String(data: data, encoding: .utf8)
    }

    /// Generic GraphQL call with a long timeout (extension install = download + APK->JAR conversion on an interpreter-only JVM).
    static func gql(_ query: String, timeout: TimeInterval = 900) async -> String {
        guard let url = URL(string: "http://127.0.0.1:4567/api/graphql"),
              let body = try? JSONSerialization.data(withJSONObject: ["query": query]) else { return "{\"error\":\"bad request\"}" }
        var req = URLRequest(url: url); req.httpMethod = "POST"; req.timeoutInterval = timeout; req.httpBody = body
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        let cfg = URLSessionConfiguration.ephemeral; cfg.timeoutIntervalForRequest = timeout; cfg.timeoutIntervalForResource = timeout
        guard let (data, _) = try? await URLSession(configuration: cfg).data(for: req) else { return "{\"error\":\"no response\"}" }
        return String(data: data, encoding: .utf8) ?? "{\"error\":\"bad utf8\"}"
    }
    private static func dig(_ json: String, _ path: [String]) -> Any? {
        guard let d = json.data(using: .utf8), var cur = try? JSONSerialization.jsonObject(with: d) as Any else { return nil }
        for k in path { guard let m = cur as? [String: Any], let n = m[k] else { return nil }; cur = n }
        return cur
    }

    /// End-to-end proof: add Keiyoushi repo -> fetch extension list -> install MangaDex -> load popular manga through the extension.
    static func extensionTest(progress: @escaping @MainActor (String) -> Void) async {
        let repo = "https://raw.githubusercontent.com/keiyoushi/extensions/repo/index.pb"
        var log = ""
        func step(_ t: String) async { log += t + "\n"; await progress(log) }
        await step("1/4 adding Keiyoushi store (index.pb)…")
        let r1 = await gql(#"mutation { addExtensionStore(input:{indexUrl:"\#(repo)"}) { extensionStore { name indexUrl isLegacy } } }"#)
        await step("   → \(r1.prefix(200))")
        await step("2/4 fetching extension list (downloads index)…")
        let r2 = await gql(#"mutation { fetchExtensions(input:{}) { extensions { pkgName name lang } } }"#)
        let exts = dig(r2, ["data", "fetchExtensions", "extensions"]) as? [[String: Any]] ?? []
        await step("   → \(exts.count) extensions found")
        guard !exts.isEmpty else {
            await step("   (empty) running Java network test…")
            await step(await netTest())
            return
        }
        let pkg = "eu.kanade.tachiyomi.extension.all.mangadex"
        await step("3/4 installing MangaDex (download + convert, may take minutes)…")
        let r3 = await gql(#"mutation { updateExtension(input:{id:"\#(pkg)", patch:{install:true}}) { extension { pkgName isInstalled } } }"#)
        await step("   → \(r3.prefix(300))")
        await step("4/4 loading popular manga through the extension…")
        let rs = await gql("{ sources { nodes { id name lang } } }")
        let nodes = dig(rs, ["data", "sources", "nodes"]) as? [[String: Any]] ?? []
        guard let src = nodes.first(where: { ($0["name"] as? String)?.contains("MangaDex") == true && ($0["lang"] as? String) == "en" }) ?? nodes.first(where: { ($0["name"] as? String)?.contains("MangaDex") == true }),
              let sid = src["id"] as? String else { await step("   → MangaDex source not found: \(rs.prefix(300))"); return }
        let r4 = await gql(#"mutation { fetchSourceManga(input:{source:"\#(sid)", type:POPULAR, page:1}) { mangas { title } hasNextPage } }"#)
        let mangas = dig(r4, ["data", "fetchSourceManga", "mangas"]) as? [[String: Any]] ?? []
        if mangas.isEmpty { await step("   → no manga: \(r4.prefix(400))") }
        else { await step("✅ WORKS: \(mangas.count) manga, e.g. " + mangas.prefix(3).compactMap { $0["title"] as? String }.joined(separator: " | ")) }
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
    @State private var debugOn = FileManager.default.fileExists(atPath: debugFlagPath)

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Button { run { await Engine.selfTest() } } label: { row("1. JVM self-test") }
            Button { startServer() } label: { row("2. Start Suwayomi server") }
            Button { run { await Engine.sourcesQuery() } } label: { row("3. Query sources (GraphQL)") }
            Button { extTest() } label: { row("4. Extension test (Keiyoushi → MangaDex)") }
            Button { run { await Engine.netTest() } } label: { row("5. Java network test") }
            Button { toggleDebug() } label: { row(debugOn ? "Server debug logs: ON (restart app)" : "Server debug logs: OFF") }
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
    private func toggleDebug() {
        if debugOn { try? FileManager.default.removeItem(atPath: debugFlagPath) }
        else { FileManager.default.createFile(atPath: debugFlagPath, contents: Data()) }
        debugOn = FileManager.default.fileExists(atPath: debugFlagPath)
    }
    private func run(_ f: @escaping () async -> String) {
        busy = true
        Task { out = await f(); busy = false; refreshLog() }
    }
    private func extTest() {
        busy = true; out = ""
        Task { await Engine.extensionTest { out = $0 }; busy = false; refreshLog() }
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
