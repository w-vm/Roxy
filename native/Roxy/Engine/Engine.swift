import SwiftUI

enum Engine {
    /// Boots the embedded JVM and runs Hello.run(); returns text for the self-test card.
    static func selfTest() async -> String {
        await withCheckedContinuation { c in
            DispatchQueue.global(qos: .userInitiated).async {
                let home = Bundle.main.bundlePath + "/jdk"
                guard let jar = Bundle.main.path(forResource: "hello", ofType: "jar") else {
                    c.resume(returning: "hello.jar missing in bundle"); return
                }
                c.resume(returning: JVMBridge.callStaticString("Hello", method: "run", javaHome: home, classPath: jar))
            }
        }
    }
}

struct EngineTestCard: View {
    @State private var out = ""
    @State private var log = JVMBridge.lastLog()
    @State private var busy = false
    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Button {
                busy = true
                Task { out = await Engine.selfTest(); busy = false; log = JVMBridge.lastLog() }
            } label: {
                HStack { Text("Engine self-test (JVM)").font(.system(size: 15, weight: .medium)); Spacer(); if busy { ProgressView() } }
            }
            .buttonStyle(.plain)
            if !log.isEmpty {
                Text("Last JVM log:").font(.caption.weight(.semibold))
                Text(log).font(.system(size: 9, design: .monospaced)).foregroundStyle(.secondary).textSelection(.enabled)
                Button("Clear log") { JVMBridge.clearLog(); log = "" }.font(.caption)
            }
            if !out.isEmpty { Text(out).font(.caption.monospaced()).foregroundStyle(.secondary).textSelection(.enabled) }
        }
        .padding(16)
        .glassEffect(.regular, in: RoundedRectangle(cornerRadius: 22))
    }
}
