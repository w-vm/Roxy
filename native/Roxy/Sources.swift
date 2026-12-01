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

/// Talks to a Suwayomi-Server (the thing that actually runs Mihon/Tachiyomi extensions) over GraphQL.
/// With `baseUrl == LocalEngine.base` it is the engine built into the app.
struct SuwayomiSource: MangaSource {
    let def: SourceDef
    var genres: [String] { [] }
    var kinds: [(String, String)] { [] }
    var server: String { def.baseUrl ?? "" }
    var sid: String { String(def.id.split(separator: "@").first ?? "") }

    private func lit(_ s: String) -> String {   // JSON string == valid GraphQL string literal
        (try? JSONSerialization.data(withJSONObject: [s], options: []))
            .flatMap { String(data: $0, encoding: .utf8) }.map { String($0.dropFirst().dropLast()) } ?? "\"\""
    }
    func gql(_ query: String) async throws -> [String: Any] {
        if server == LocalEngine.base, await !LocalEngine.shared.ensureUp() {
            throw NSError(domain: "Suwayomi", code: 0, userInfo: [NSLocalizedDescriptionKey: "The built-in engine could not start."])
        }
        guard let u = URL(string: server + "/api/graphql"),
              let body = try? JSONSerialization.data(withJSONObject: ["query": query]) else { throw URLError(.badURL) }
        var r = URLRequest(url: u)
        r.httpMethod = "POST"; r.timeoutInterval = 300; r.httpBody = body
        r.setValue("application/json", forHTTPHeaderField: "Content-Type")
        let (d, _) = try await URLSession.shared.data(for: r)
        guard let j = try JSONSerialization.jsonObject(with: d) as? [String: Any] else { throw URLError(.cannotParseResponse) }
        if let e = (j["errors"] as? [[String: Any]])?.first {
            throw NSError(domain: "Suwayomi", code: 0, userInfo: [NSLocalizedDescriptionKey: (e["message"] as? String) ?? "Server error"])
        }
        return (j["data"] as? [String: Any]) ?? [:]
    }
    func mangaId(_ m: Manga) -> Int { Int(m.id.dropFirst(2)) ?? 0 }
    private func abs(_ path: String) -> String { path.hasPrefix("http") ? path : server + path }

    func list(page: Int, query: String, filter: Filter) async throws -> [Manga] {
        let q = query.trimmingCharacters(in: .whitespaces)
        let kind = q.isEmpty ? "type:POPULAR" : "type:SEARCH, query:\(lit(q))"
        let d = try await gql("mutation { fetchSourceManga(input:{source:\(lit(sid)), \(kind), page:\(page + 1)}) { mangas { id title thumbnailUrl description } } }")
        let arr = ((d["fetchSourceManga"] as? [String: Any])?["mangas"] as? [[String: Any]]) ?? []
        return arr.compactMap { m in
            guard let id = m["id"] as? Int, let t = m["title"] as? String else { return nil }
            return Manga(id: "sw\(id)", title: t, cover: abs(m["thumbnailUrl"] as? String ?? "/api/v1/manga/\(id)/thumbnail"),
                         desc: Translator.clean(m["description"] as? String ?? ""), sourceId: def.id)
        }
    }
    func details(_ m: Manga) async -> String? {
        guard let d = try? await gql("mutation { fetchManga(input:{id:\(mangaId(m))}) { manga { description } } }") else { return nil }
        return (((d["fetchManga"] as? [String: Any])?["manga"] as? [String: Any])?["description"] as? String).map(Translator.clean)
    }
    func chapters(_ m: Manga) async throws -> [Chapter] {
        let mid = mangaId(m)
        let d = try await gql("mutation { fetchChapters(input:{mangaId:\(mid)}) { chapters { id name chapterNumber sourceOrder } } }")
        let a = ((d["fetchChapters"] as? [String: Any])?["chapters"] as? [[String: Any]]) ?? []
        return a.compactMap { c in
            guard let cid = c["id"] as? Int, let order = c["sourceOrder"] as? Int else { return nil }
            let n = (c["chapterNumber"] as? Double).flatMap { $0 >= 0 ? $0 : nil } ?? Double(order)
            return Chapter(id: "\(mid):\(order):\(cid)", name: c["name"] as? String ?? "Chapter \(order)", number: n)
        }
    }
    func pages(_ c: Chapter) async throws -> [String] {
        let p = c.id.split(separator: ":")
        guard p.count == 3, let cid = Int(p[2]) else { throw URLError(.badURL) }
        let d = try await gql("mutation { fetchChapterPages(input:{chapterId:\(cid)}) { pages } }")
        let pages = ((d["fetchChapterPages"] as? [String: Any])?["pages"] as? [String]) ?? []
        if pages.isEmpty { throw NSError(domain: "Suwayomi", code: 0, userInfo: [NSLocalizedDescriptionKey: "Server returned no pages."]) }
        return pages.map(abs)
    }
}
