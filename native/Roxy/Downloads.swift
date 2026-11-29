import Foundation
import Observation
import UserNotifications

final class NoteDelegate: NSObject, UNUserNotificationCenterDelegate {
    func userNotificationCenter(_ c: UNUserNotificationCenter, willPresent n: UNNotification) async -> UNNotificationPresentationOptions { [.banner, .sound] }
}

struct DLItem: Codable, Identifiable, Hashable {
    var manga: Manga
    var chapter: Chapter
    var count: Int
    var id: String { chapter.id }
}

/// Offline chapters: pages are saved under Application Support/Downloads/<chapter>/.
@Observable final class Downloads {
    var items: [DLItem] = []
    var progress: [String: Double] = [:]
    var error: String?
    var jobTitle = ""
    var jobChapter = ""
    var jobDone = 0
    var jobTotal = 0
    var hidden = false
    var finished: String?
    @ObservationIgnored private let noteDelegate = NoteDelegate()
    var active: Bool { jobTotal > 0 }
    var pct: Double { jobTotal == 0 ? 0 : min(1, (Double(jobDone) + (progress.values.max() ?? 0)) / Double(jobTotal)) }

    private func enqueue(_ m: Manga, _ n: Int) {
        guard n > 0 else { return }
        if jobTotal == 0 {
            hidden = false; finished = nil; jobDone = 0; jobTotal = n; jobTitle = m.title
            let c = UNUserNotificationCenter.current()
            c.delegate = noteDelegate
            c.requestAuthorization(options: [.alert, .sound]) { _, _ in }
        } else { jobTotal += n }
    }
    private func step() {
        jobDone += 1
        guard jobDone >= jobTotal else { return }
        let t = jobTitle, n = jobTotal
        jobTotal = 0; jobDone = 0
        let text = "\(n) \(n == 1 ? "chapter" : "chapters") of \(t) downloaded"
        finished = text; hidden = false
        let content = UNMutableNotificationContent()
        content.title = "Download complete"; content.body = text; content.sound = .default
        UNUserNotificationCenter.current().add(UNNotificationRequest(identifier: UUID().uuidString, content: content, trigger: nil))
        Task { try? await Task.sleep(for: .seconds(4)); if finished == text { finished = nil } }
    }
    @ObservationIgnored private let dir: URL

    init() {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        dir = base.appendingPathComponent("Downloads", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        if let d = UserDefaults.standard.data(forKey: "dl"),
           let v = try? JSONDecoder().decode([DLItem].self, from: d) { items = v }
    }

    private func folder(_ c: Chapter) -> URL {
        let safe = c.id.map { $0.isLetter || $0.isNumber ? String($0) : "_" }.joined()
        return dir.appendingPathComponent(safe, isDirectory: true)
    }
    private func persist() {
        UserDefaults.standard.set(try? JSONEncoder().encode(items), forKey: "dl")
    }

    func has(_ c: Chapter) -> Bool { items.contains { $0.chapter.id == c.id } }
    func count(for m: Manga) -> Int { items.filter { $0.manga.id == m.id }.count }
    func chapters(for m: Manga) -> [Chapter] {
        items.filter { $0.manga.id == m.id }.map(\.chapter).sorted { $0.number < $1.number }
    }
    var titles: [Manga] {
        var seen = Set<String>(), out: [Manga] = []
        for i in items where seen.insert(i.manga.id).inserted { out.append(i.manga) }
        return out
    }

    /// Local page URLs, or nil if this chapter is not (fully) downloaded.
    func pages(_ c: Chapter) -> [String]? {
        guard let it = items.first(where: { $0.chapter.id == c.id }) else { return nil }
        let f = folder(c)
        let urls = (0..<it.count).map { f.appendingPathComponent("\($0).img") }
        guard urls.allSatisfy({ FileManager.default.fileExists(atPath: $0.path) }) else { return nil }
        return urls.map(\.absoluteString)
    }

    func get(_ m: Manga, _ c: Chapter, _ src: MangaSource) async {
        guard !has(c), progress[c.id] == nil else { return }
        enqueue(m, 1)
        await fetch(m, c, src)
    }

    private func fetch(_ m: Manga, _ c: Chapter, _ src: MangaSource) async {
        guard !has(c), progress[c.id] == nil else { step(); return }
        jobChapter = c.name
        progress[c.id] = 0
        let f = folder(c)
        do {
            let pages = try await src.pages(c)
            guard !pages.isEmpty else { throw URLError(.zeroByteResource) }
            try? FileManager.default.removeItem(at: f)
            try FileManager.default.createDirectory(at: f, withIntermediateDirectories: true)
            for (i, p) in pages.enumerated() {
                guard let u = URL(string: p) else { throw URLError(.badURL) }
                let (d, _) = try await URLSession.shared.data(from: u)
                try d.write(to: f.appendingPathComponent("\(i).img"))
                progress[c.id] = Double(i + 1) / Double(pages.count)
            }
            items.append(DLItem(manga: m, chapter: c, count: pages.count))
            persist()
        } catch {
            try? FileManager.default.removeItem(at: f)
            self.error = "\(c.name): \(error.localizedDescription)"
        }
        progress[c.id] = nil
        step()
    }

    func getAll(_ m: Manga, _ list: [Chapter], _ src: MangaSource) async {
        let todo = list.filter { !has($0) && progress[$0.id] == nil }
        enqueue(m, todo.count)
        for c in todo { await fetch(m, c, src) }
    }

    func remove(_ c: Chapter) {
        try? FileManager.default.removeItem(at: folder(c))
        items.removeAll { $0.chapter.id == c.id }
        persist()
    }
    func removeAll(_ m: Manga) {
        for i in items where i.manga.id == m.id { try? FileManager.default.removeItem(at: folder(i.chapter)) }
        items.removeAll { $0.manga.id == m.id }
        persist()
    }
}
