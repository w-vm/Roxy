import Foundation

struct Manga: Identifiable, Codable, Hashable {
    var id: String
    var title: String
    var cover: String
    var desc: String
    var sourceId: String
}
struct Chapter: Identifiable, Codable, Hashable {
    var id: String
    var name: String
    var number: Double
    var ext: String? = nil   // external reader link (official publisher)
}
struct SourceDef: Codable, Identifiable, Hashable {
    var id: String
    var name: String
    var lang: String
    var type: String
    var baseUrl: String?
    var nsfw: Bool?
}
struct RepoIndex: Codable {
    var name: String
    var sources: [SourceDef]
}

/// Entry of a Mihon / Tachiyomi / Suwayomi style extension index (index.min.json).
struct ExtSource: Codable { var name: String?; var lang: String?; var baseUrl: String? }
struct ExtEntry: Codable {
    var name: String
    var pkg: String
    var lang: String
    var nsfw: Int?
    var sources: [ExtSource]?
    var def: SourceDef {
        SourceDef(id: pkg, name: name.replacingOccurrences(of: "Tachiyomi: ", with: ""),
                  lang: lang, type: "tachiyomi", baseUrl: sources?.first?.baseUrl, nsfw: nsfw == 1)
    }
}

/// Where the reader stopped in a title.
struct ReadPos: Codable, Hashable {
    var chapterId: String
    var number: Double
    var name: String
    var page: Int
    var total: Int
}

struct SyncData: Codable {
    var library: [Manga]
    var read: [String]
    var repos: [String]
    var installed: [SourceDef]
    var nick: String? = nil
    var avatar: String? = nil
    var progress: [String: ReadPos]? = nil
}
