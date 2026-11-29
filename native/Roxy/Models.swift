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
