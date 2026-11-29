import Foundation
import Observation

let defaultRepo = "https://raw.githubusercontent.com/w-vm/roxy/main/catalog/index.json"

@Observable final class Store {
    var library: [Manga] = []
    var installed: [SourceDef] = []
    var repos: [String] = []
    var currentSource: String = "mangadex"
    var read: Set<String> = []

    init() {
        let d = UserDefaults.standard
        func load<T: Decodable>(_ k: String, _ t: T.Type) -> T? {
            d.data(forKey: k).flatMap { try? JSONDecoder().decode(t, from: $0) }
        }
        library = load("lib", [Manga].self) ?? []
        installed = load("src", [SourceDef].self) ?? [SourceDef(id: "mangadex", name: "MangaDex", lang: "multi", type: "mangadex")]
        repos = load("repos", [String].self) ?? [defaultRepo]
        read = Set(load("read", [String].self) ?? [])
    }
    func save() {
        let d = UserDefaults.standard
        let e = JSONEncoder()
        d.set(try? e.encode(library), forKey: "lib")
        d.set(try? e.encode(installed), forKey: "src")
        d.set(try? e.encode(repos), forKey: "repos")
        d.set(try? e.encode(Array(read)), forKey: "read")
    }
    func inLibrary(_ m: Manga) -> Bool { library.contains { $0.id == m.id } }
    func toggle(_ m: Manga) {
        if let i = library.firstIndex(where: { $0.id == m.id }) { library.remove(at: i) } else { library.append(m) }
        save()
    }
    func markRead(_ c: Chapter) { read.insert(c.id); save() }
    func install(_ s: SourceDef) { if !installed.contains(where: { $0.id == s.id }) { installed.append(s); save() } }
    func uninstall(_ s: SourceDef) { installed.removeAll { $0.id == s.id }; save() }
    func addRepo(_ u: String) { if !repos.contains(u) { repos.append(u); save() } }
    func removeRepo(_ u: String) { repos.removeAll { $0 == u }; save() }
    func source(_ id: String) -> MangaSource? {
        installed.first { $0.id == id }.flatMap(makeSource)
    }
    func fetchRepo(_ u: String) async throws -> RepoIndex {
        let (d, _) = try await URLSession.shared.data(from: URL(string: u)!)
        return try JSONDecoder().decode(RepoIndex.self, from: d)
    }
}
