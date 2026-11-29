import Foundation

protocol MangaSource {
    var def: SourceDef { get }
    func popular(page: Int) async throws -> [Manga]
    func search(_ q: String) async throws -> [Manga]
    func chapters(_ m: Manga) async throws -> [Chapter]
    func pages(_ c: Chapter) async throws -> [String]
}

func makeSource(_ d: SourceDef) -> MangaSource? {
    switch d.type {
    case "mangadex": return MangaDexSource(def: d)
    default: return nil  // "tachiyomi" = Android extension (APK), cannot run on iOS
    }
}

struct MangaDexSource: MangaSource {
    let def: SourceDef

    func get(_ path: String, _ q: [(String, String)]) async throws -> [String: Any] {
        var c = URLComponents(string: "https://api.mangadex.org" + path)!
        c.queryItems = q.map { URLQueryItem(name: $0.0, value: $0.1) }
        var r = URLRequest(url: c.url!)
        r.setValue("Roxy/1.0", forHTTPHeaderField: "User-Agent")
        let (d, _) = try await URLSession.shared.data(for: r)
        return (try JSONSerialization.jsonObject(with: d) as? [String: Any]) ?? [:]
    }
    var base: [(String, String)] {
        [("limit", "30"), ("includes[]", "cover_art"), ("contentRating[]", "safe"),
         ("contentRating[]", "suggestive"), ("availableTranslatedLanguage[]", "en"), ("availableTranslatedLanguage[]", "ar")]
    }
    func parse(_ j: [String: Any]) -> [Manga] {
        (j["data"] as? [[String: Any]] ?? []).compactMap { m in
            guard let id = m["id"] as? String, let a = m["attributes"] as? [String: Any] else { return nil }
            let t = a["title"] as? [String: String] ?? [:]
            let title = t["en"] ?? t.values.first ?? "Untitled"
            let ds = a["description"] as? [String: String] ?? [:]
            let d = ds["ar"] ?? ds["en"] ?? ds.values.first ?? ""
            var cover = ""
            for r in m["relationships"] as? [[String: Any]] ?? [] where (r["type"] as? String) == "cover_art" {
                if let fn = (r["attributes"] as? [String: Any])?["fileName"] as? String {
                    cover = "https://uploads.mangadex.org/covers/\(id)/\(fn).256.jpg"
                }
            }
            return Manga(id: id, title: title, cover: cover, desc: d, sourceId: def.id)
        }
    }
    func popular(page: Int) async throws -> [Manga] {
        parse(try await get("/manga", base + [("order[followedCount]", "desc"), ("offset", String(page * 30))]))
    }
    func search(_ q: String) async throws -> [Manga] {
        parse(try await get("/manga", base + [("title", q)]))
    }
    func chapters(_ m: Manga) async throws -> [Chapter] {
        let j = try await get("/manga/\(m.id)/feed", [("limit", "500"), ("translatedLanguage[]", "en"), ("translatedLanguage[]", "ar"),
            ("order[chapter]", "asc"), ("contentRating[]", "safe"), ("contentRating[]", "suggestive"),
            ("contentRating[]", "erotica"), ("contentRating[]", "pornographic")])
        return (j["data"] as? [[String: Any]] ?? []).compactMap { c in
            guard let id = c["id"] as? String, let a = c["attributes"] as? [String: Any] else { return nil }
            if (a["pages"] as? Int ?? 0) == 0 { return nil }
            let n = a["chapter"] as? String ?? ""
            let t = a["title"] as? String ?? ""
            let name = "Ch. \(n)" + (t.isEmpty ? "" : " — \(t)")
            return Chapter(id: id, name: name, number: Double(n) ?? 0)
        }
    }
    func pages(_ c: Chapter) async throws -> [String] {
        let j = try await get("/at-home/server/\(c.id)", [])
        guard let base = j["baseUrl"] as? String, let ch = j["chapter"] as? [String: Any],
              let hash = ch["hash"] as? String, let files = ch["data"] as? [String] else { return [] }
        return files.map { "\(base)/data/\(hash)/\($0)" }
    }
}
