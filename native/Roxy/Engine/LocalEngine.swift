import Foundation
import Observation

/// Starts the embedded Suwayomi server on demand and tells callers when it is ready.
@MainActor @Observable final class LocalEngine {
    static let shared = LocalEngine()
    static let base = "http://127.0.0.1:4567"

    enum State: Equatable { case idle, starting, up, failed(String) }
    var state: State = .idle
    @ObservationIgnored private var pending: Task<Bool, Never>?

    /// True once the server answers. The first start takes ~20s; later calls return immediately.
    func ensureUp() async -> Bool {
        if state == .up { return true }
        if let pending { return await pending.value }
        let t = Task<Bool, Never> { [self] in
            state = .starting
            if await Engine.serverAbout() == nil {
                let r = await Engine.startServer()
                if r.hasPrefix("start failed") || r.hasPrefix("suwayomi-server.jar") {
                    state = .failed(r); return false
                }
            }
            for _ in 0..<150 {
                if await Engine.serverAbout() != nil { state = .up; return true }
                try? await Task.sleep(nanoseconds: 2_000_000_000)
            }
            state = .failed("The engine did not start in time.")
            return false
        }
        pending = t
        let ok = await t.value
        pending = nil
        return ok
    }
}
