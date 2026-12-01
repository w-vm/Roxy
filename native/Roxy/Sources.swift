import Foundation

struct Filter: Equatable {
    var kind: String = ""          // "", "ja", "ko", "zh"
    var tags: Set<String> = []     // genre names
}

protocol MangaSource {
    var def: SourceDef { get }
    var genres: [String] { get }
    var kinds: [(String, String)] { get }
    func list(page: Int, query: String, filter: Filter) async throws -> [Manga]
    func chapters(_ m: Manga) async throws -> [Chapter]
    func pages(_ c: Chapter) async throws -> [String]
    func details(_ m: Manga) async -> String?
}

func makeSource(_ d: SourceDef) -> MangaSource? {
    switch d.type {
    case "mangadex": return MangaDexSource(def: d)
    case "suwayomi": return SuwayomiSource(def: d)
    default: return nil  // "tachiyomi" = Android extension (APK), cannot run on iOS
    }
}

enum MDTags { static var ids: [String: String] = [:] }

struct MangaDexSource: MangaSource {
    let def: SourceDef
    let pageSize = 30

    var genres: [String] {
        ["Action", "Adventure", "Comedy", "Drama", "Fantasy", "Isekai", "Ecchi", "Harem", "Romance", "Sci-Fi",
         "Slice of Life", "School Life", "Supernatural", "Horror", "Psychological", "Mystery", "Sports",
         "Martial Arts", "Mecha", "Historical", "Magic", "Monsters", "Reincarnation", "Villainess", "Tragedy", "Hentai"]
    }
    var kinds: [(String, String)] { [("", "All"), ("ja", "Manga"), ("ko", "Manhwa"), ("zh", "Manhua")] }

    func get(_ path: String, _ q: [(String, String)]) async throws -> [String: Any] {
        var c = URLComponents(string: "https://api.mangadex.org" + path)!
        if !q.isEmpty { c.queryItems = q.map { URLQueryItem(name: $0.0, value: $0.1) } }
        var r = URLRequest(url: c.url!)
        r.setValue("Roxy/1.0", forHTTPHeaderField: "User-Agent")
        r.timeoutInterval = 30
        for attempt in 0..<3 {
            let (d, resp) = try await URLSession.shared.data(for: r)
            let code = (resp as? HTTPURLResponse)?.statusCode ?? 200
            if code == 429 || code >= 500 {
                try await Task.sleep(nanoseconds: UInt64(attempt + 1) * 1_200_000_000)
                continue
            }
            let j = (try JSONSerialization.jsonObject(with: d) as? [String: Any]) ?? [:]
            if code >= 400 {
                let msg = ((j["errors"] as? [[String: Any]])?.first?["detail"] as? String) ?? "HTTP \(code)"
                throw NSError(domain: "MangaDex", code: code, userInfo: [NSLocalizedDescriptionKey: msg])
            }
            return j
        }
        throw NSError(domain: "MangaDex", code: 429, userInfo: [NSLocalizedDescriptionKey: "MangaDex is busy, try again in a moment."])
    }

    func tagIds(_ names: Set<String>) async -> [String] {
        if MDTags.ids.isEmpty, let j = try? await get("/manga/tag", []) {
            for t in j["data"] as? [[String: Any]] ?? [] {
                if let id = t["id"] as? String,
                   let n = ((t["attributes"] as? [String: Any])?["name"] as? [String: String])?["en"] { MDTags.ids[n] = id }
            }
        }
        return names.compactMap { MDTags.ids[$0] }
    }

    func parse(_ j: [String: Any]) -> [Manga] {
        (j["data"] as? [[String: Any]] ?? []).compactMap { m in
            guard let id = m["id"] as? String, let a = m["attributes"] as? [String: Any] else { return nil }
            let t = a["title"] as? [String: String] ?? [:]
            let title = t["en"] ?? t.values.first ?? "Untitled"
            let ds = a["description"] as? [String: String] ?? [:]
            let d = Translator.clean(ds["ar"] ?? ds["en"] ?? ds.values.first ?? "")
            var cover = ""
            for r in m["relationships"] as? [[String: Any]] ?? [] where (r["type"] as? String) == "cover_art" {
                if let fn = (r["attributes"] as? [String: Any])?["fileName"] as? String {
                    cover = "https://uploads.mangadex.org/covers/\(id)/\(fn).256.jpg"
                }
            }
            return Manga(id: id, title: title, cover: cover, desc: d, sourceId: def.id)
        }
    }

    func list(page: Int, query: String, filter: Filter) async throws -> [Manga] {
        var q: [(String, String)] = [
            ("limit", String(pageSize)), ("offset", String(page * pageSize)), ("includes[]", "cover_art"),
            ("hasAvailableChapters", "true"),
            ("availableTranslatedLanguage[]", "en"), ("availableTranslatedLanguage[]", "ar"),
        ]
        let adult = filter.tags.contains("Hentai")
        for r in adult ? ["erotica", "pornographic"] : ["safe", "suggestive"] { q.append(("contentRating[]", r)) }
        let t = query.trimmingCharacters(in: .whitespaces)
        if t.isEmpty { q.append(("order[followedCount]", "desc")) } else { q += [("title", t), ("order[relevance]", "desc")] }
        if !filter.kind.isEmpty {
            q.append(("originalLanguage[]", filter.kind))
            if filter.kind == "zh" { q.append(("originalLanguage[]", "zh-hk")) }
        }
        let ids = await tagIds(filter.tags.subtracting(["Hentai"]))
        for i in ids { q.append(("includedTags[]", i)) }
        if ids.count > 1 { q.append(("includedTagsMode", "AND")) }
        return parse(try await get("/manga", q))
    }

    func chapters(_ m: Manga) async throws -> [Chapter] {
        var out: [Chapter] = [], seen = Set<String>()
        for page in 0..<4 {
            let j = try await get("/manga/\(m.id)/feed", [
                ("limit", "500"), ("offset", String(page * 500)),
                ("translatedLanguage[]", "en"), ("translatedLanguage[]", "ar"),
                ("order[chapter]", "asc"), ("contentRating[]", "safe"), ("contentRating[]", "suggestive"),
                ("contentRating[]", "erotica"), ("contentRating[]", "pornographic")])
            let data = j["data"] as? [[String: Any]] ?? []
            for c in data {
                guard let id = c["id"] as? String, let a = c["attributes"] as? [String: Any] else { continue }
                let ext = a["externalUrl"] as? String
                if ext == nil && (a["pages"] as? Int ?? 0) == 0 { continue }
                let n = a["chapter"] as? String ?? ""
                if !seen.insert(n.isEmpty ? id : n).inserted { continue }
                let t = a["title"] as? String ?? ""
                out.append(Chapter(id: id, name: "Ch. \(n.isEmpty ? "?" : n)" + (t.isEmpty ? "" : " — \(t)"), number: Double(n) ?? 0, ext: ext))
            }
            if data.count < 500 { break }
        }
        return out
    }

    func details(_ m: Manga) async -> String? { nil }

    func pages(_ c: Chapter) async throws -> [String] {
        let j = try await get("/at-home/server/\(c.id)", [("forcePort443", "true")])
        guard let base = j["baseUrl"] as? String, let ch = j["chapter"] as? [String: Any],
              let hash = ch["hash"] as? String else {
            throw NSError(domain: "MangaDex", code: 0, userInfo: [NSLocalizedDescriptionKey: "Chapter not available."])
        }
        var files = ch["data"] as? [String] ?? []
        var mode = "data"
        if files.isEmpty { files = ch["dataSaver"] as? [String] ?? []; mode = "data-saver" }
        if files.isEmpty {
            throw NSError(domain: "MangaDex", code: 0, userInfo: [NSLocalizedDescriptionKey: "This chapter has no pages."])
        }
        return files.map { "\(base)/\(mode)/\(hash)/\($0)" }
    }
}

/// Talks to a Suwayomi-Server (the thing that actually runs Mihon/Tachiyomi extensions).
struct SuwayomiSource: MangaSource {
    let def: SourceDef
    var genres: [String] { [] }
    var kinds: [(String, String)] { [] }
    var server: String { def.baseUrl ?? "" }
    var sid: String { String(def.id.split(separator: "@").first ?? "") }

    func json(_ p: String) async throws -> Any {
        if server == LocalEngine.base, await !LocalEngine.shared.ensureUp() {
            throw NSError(domain: "Suwayomi", code: 0, userInfo: [NSLocalizedDescriptionKey: "The built-in engine could not start."])
        }
        guard let u = URL(string: server + p) else { throw URLError(.badURL) }
        var r = URLRequest(url: u)
        r.timeoutInterval = 120
        let (d, resp) = try await URLSession.shared.data(for: r)
        if let h = resp as? HTTPURLResponse, h.statusCode >= 400 {
            throw NSError(domain: "Suwayomi", code: h.statusCode,
                          userInfo: [NSLocalizedDescriptionKey: "Server returned \(h.statusCode) for \(p)"])
        }
        return try JSONSerialization.jsonObject(with: d)
    }
    func mangaId(_ m: Manga) -> String { String(m.id.dropFirst(2)) }

    func list(page: Int, query: String, filter: Filter) async throws -> [Manga] {
        let q = query.trimmingCharacters(in: .whitespaces)
        let path = q.isEmpty ? "/api/v1/source/\(sid)/popular/\(page + 1)"
            : "/api/v1/source/\(sid)/search?searchTerm=\(q.addingPercentEncoding(withAllowedCharacters: .alphanumerics) ?? "")&pageNum=\(page + 1)"
        guard let j = try await json(path) as? [String: Any] else { return [] }
        return (j["mangaList"] as? [[String: Any]] ?? []).compactMap { m in
            guard let id = m["id"] as? Int, let t = m["title"] as? String else { return nil }
            return Manga(id: "sw\(id)", title: t, cover: "\(server)/api/v1/manga/\(id)/thumbnail",
                         desc: Translator.clean(m["description"] as? String ?? ""), sourceId: def.id)
        }
    }
    func details(_ m: Manga) async -> String? {
        guard let j = try? await json("/api/v1/manga/\(mangaId(m))?onlineFetch=true") as? [String: Any] else { return nil }
        return (j["description"] as? String).map(Translator.clean)
    }
    func chapters(_ m: Manga) async throws -> [Chapter] {
        let mid = mangaId(m)
        guard let a = try await json("/api/v1/manga/\(mid)/chapters?onlineFetch=true") as? [[String: Any]] else { return [] }
        return a.compactMap { c in
            guard let idx = c["index"] as? Int else { return nil }
            let n = (c["chapterNumber"] as? Double).flatMap { $0 >= 0 ? $0 : nil } ?? Double(idx)
            return Chapter(id: "\(mid):\(idx)", name: c["name"] as? String ?? "Chapter \(idx)", number: n)
        }
    }
    func pages(_ c: Chapter) async throws -> [String] {
        let p = c.id.split(separator: ":")
        guard p.count == 2 else { throw URLError(.badURL) }
        guard let j = try await json("/api/v1/manga/\(p[0])/chapter/\(p[1])") as? [String: Any],
              let n = j["pageCount"] as? Int, n > 0 else {
            throw NSError(domain: "Suwayomi", code: 0, userInfo: [NSLocalizedDescriptionKey: "Server returned no pages."])
        }
        return (0..<n).map { "\(server)/api/v1/manga/\(p[0])/chapter/\(p[1])/page/\($0)" }
    }
}
