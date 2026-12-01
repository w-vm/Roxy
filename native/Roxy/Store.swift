import Foundation
import Observation

/// Official catalog lives on the native branch (the old main/ path 404s).
let defaultRepo = "https://raw.githubusercontent.com/w-vm/roxy/native/catalog/index.json"
private let oldDefaultRepo = "https://raw.githubusercontent.com/w-vm/roxy/main/catalog/index.json"

@Observable final class Store {
    var library: [Manga] = []
    var installed: [SourceDef] = []
    var repos: [String] = []
    var currentSource: String = ""
    var read: Set<String> = []
    var progress: [String: ReadPos] = [:]
    var tab = 0
    var version = 0

    init() {
        let d = UserDefaults.standard
        func load<T: Decodable>(_ k: String, _ t: T.Type) -> T? {
            d.data(forKey: k).flatMap { try? JSONDecoder().decode(t, from: $0) }
        }
        library = load("lib", [Manga].self) ?? []
        // No source is enabled by default (MangaDex included): install it from Settings > Sources.
        installed = load("src2", [SourceDef].self) ?? []
        installed.removeAll { $0.baseUrl == LocalEngine.base && langGroup($0.lang) == nil }
        var r = load("repos", [String].self) ?? [defaultRepo]
        r = r.map { $0 == oldDefaultRepo ? defaultRepo : $0 }
        repos = r
        read = Set(load("read", [String].self) ?? [])
        progress = load("progress", [String: ReadPos].self) ?? [:]
        currentSource = d.string(forKey: "curSrc") ?? ""
    }
    func save(bump: Bool = true) {
        let d = UserDefaults.standard
        let e = JSONEncoder()
        d.set(try? e.encode(library), forKey: "lib")
        d.set(try? e.encode(installed), forKey: "src2")
        d.set(try? e.encode(repos), forKey: "repos")
        d.set(try? e.encode(Array(read)), forKey: "read")
        d.set(try? e.encode(progress), forKey: "progress")
        d.set(currentSource, forKey: "curSrc")
        if bump { version += 1 }
    }
    func inLibrary(_ m: Manga) -> Bool { library.contains { $0.id == m.id } }
    func toggle(_ m: Manga) {
        if let i = library.firstIndex(where: { $0.id == m.id }) { library.remove(at: i) } else { library.append(m) }
        save()
    }
    func markRead(_ c: Chapter) { read.insert(c.id); save() }
    func setProgress(_ m: Manga, _ c: Chapter, page: Int, total: Int, bump: Bool = false) {
        progress[m.id] = ReadPos(chapterId: c.id, number: c.number, name: c.name, page: page, total: total)
        UserDefaults.standard.set(try? JSONEncoder().encode(progress), forKey: "progress")
        if bump { version += 1 }
    }
    func install(_ s: SourceDef) {
        if !installed.contains(where: { $0.id == s.id }) { installed.append(s); save() }
    }
    func uninstall(_ s: SourceDef) { installed.removeAll { $0.id == s.id }; save() }
    func addRepo(_ u: String) { if !u.isEmpty && !repos.contains(u) { repos.append(u); save() } }
    func removeRepo(_ u: String) { repos.removeAll { $0 == u }; save() }
    func source(_ id: String) -> MangaSource? {
        installed.first { $0.id == id }.flatMap(makeSource)
    }

    // MARK: repositories

    /// Accepts Roxy catalogs and Mihon/Tachiyomi indexes. index.pb (protobuf) and the
    /// keiyoushi web page are mapped to the JSON index that sits next to them.
    func candidates(_ u: String) -> [String] {
        let s = u.trimmingCharacters(in: .whitespacesAndNewlines)
        if s.contains("keiyoushi.github.io") {
            return ["https://raw.githubusercontent.com/keiyoushi/extensions/repo/index.min.json"]
        }
        if s.hasSuffix(".pb") { let b = String(s.dropLast(3)); return [b + ".min.json", b + ".json"] }
        if s.hasSuffix("/") { return [s + "index.min.json", s + "index.json"] }
        return [s]
    }
    func fetchRepo(_ u: String) async throws -> RepoIndex {
        var lastErr: Error = URLError(.badURL)
        let trimmed = u.trimmingCharacters(in: .whitespacesAndNewlines)
        if let url = URL(string: trimmed), url.host != nil, url.path.isEmpty || url.path == "/" {
            // bare host[:port] = a Suwayomi server
            let base = trimmed.hasSuffix("/") ? String(trimmed.dropLast()) : trimmed
            let (d, r) = try await URLSession.shared.data(from: URL(string: base + "/api/v1/source/list")!)
            if let h = r as? HTTPURLResponse, h.statusCode != 200 { throw URLError(.badServerResponse) }
            let arr = (try JSONSerialization.jsonObject(with: d) as? [[String: Any]]) ?? []
            let defs: [SourceDef] = arr.compactMap { s in
                guard let id = (s["id"] as? String) ?? (s["id"] as? Int).map(String.init) else { return nil }
                let name = (s["displayName"] as? String) ?? (s["name"] as? String) ?? id
                return SourceDef(id: "\(id)@\(base)", name: name, lang: s["lang"] as? String ?? "",
                                 type: "suwayomi", baseUrl: base, nsfw: s["isNsfw"] as? Bool)
            }
            return RepoIndex(name: "Suwayomi · \(url.host ?? "")", sources: defs)
        }
        for c in candidates(u) {
            guard let url = URL(string: c) else { continue }
            do {
                let (d, r) = try await URLSession.shared.data(from: url)
                if let h = r as? HTTPURLResponse, h.statusCode != 200 { throw URLError(.badServerResponse) }
                if let i = try? JSONDecoder().decode(RepoIndex.self, from: d) { return i }
                let list = try JSONDecoder().decode([ExtEntry].self, from: d)
                let parts = url.pathComponents.filter { $0 != "/" }
                let name = parts.count >= 2 ? parts[0] + "/" + parts[1] : (url.host ?? "Repository")
                return RepoIndex(name: name, sources: list.map(\.def))
            } catch { lastErr = error }
        }
        throw lastErr
    }

    // MARK: sync

    func snapshot() -> SyncData {
        SyncData(library: library, read: Array(read), repos: repos, installed: installed, progress: progress)
    }
    func merge(_ r: SyncData) {
        for m in r.library where !library.contains(where: { $0.id == m.id }) { library.append(m) }
        read.formUnion(r.read)
        for (k, v) in r.progress ?? [:] {
            if let mine = progress[k] {
                if v.number > mine.number || (v.number == mine.number && v.page > mine.page) { progress[k] = v }
            } else { progress[k] = v }
        }
        for u in r.repos where !repos.contains(u) { repos.append(u) }
        for s in r.installed where !installed.contains(where: { $0.id == s.id }) { installed.append(s) }
        save(bump: false)
    }
}
