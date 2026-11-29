import SwiftUI

struct Reading: Identifiable {
    let chapters: [Chapter]
    let index: Int
    let pages: [String]
    let page: Int
    var id: String { chapters[index].id }
}

struct DetailView: View {
    @Environment(Store.self) var store
    @Environment(Downloads.self) var dl
    let manga: Manga
    @State private var chapters: [Chapter] = []
    @State private var reading: Reading?
    @Environment(\.openURL) private var openURL
    @State private var loading = true
    @State private var shown = ""
    @State private var translated = false
    @State private var translating = false
    @State private var msg: String?
    @State private var onlyExternal = false

    var splitDL: Bool { dl.count(for: manga) > 0 && chapters.contains { !dl.has($0) } }
    var ordered: [Chapter] {
        guard dl.count(for: manga) > 0 else { return chapters }
        return chapters.filter { dl.has($0) } + chapters.filter { !dl.has($0) }
    }
    var firstOther: String? { chapters.first { !dl.has($0) }?.id }
    func sectionTitle(_ t: String) -> some View {
        Text(t).font(.subheadline.weight(.semibold)).foregroundStyle(.secondary)
            .frame(maxWidth: .infinity, alignment: .leading).padding(.top, 14).padding(.bottom, 4)
    }
    var asc: [Chapter] { chapters.filter { $0.ext == nil }.sorted { $0.number < $1.number } }
    var pos: ReadPos? { store.progress[manga.id] }
    var nextId: String? {
        guard let p = pos else { return nil }
        return asc.first { $0.number > p.number }?.id
    }
    var resume: (chapter: Chapter, page: Int, label: String)? {
        let list = asc
        if list.isEmpty { return nil }
        if let p = pos {
            if let c = list.first(where: { $0.id == p.chapterId }), !store.read.contains(c.id) {
                return (c, p.page, "Continue · " + shortName(c) + " · p. \(p.page + 1)")
            }
            if let n = list.first(where: { $0.number > p.number }) {
                return (n, 0, "Next · " + shortName(n))
            }
            return nil
        }
        return (list[0], 0, "Start reading")
    }
    func shortName(_ c: Chapter) -> String { c.name.components(separatedBy: " — ").first ?? c.name }
    func startPage(_ c: Chapter) -> Int {
        if let p = pos, p.chapterId == c.id, !store.read.contains(c.id) { return p.page }
        return 0
    }
    func tag(_ c: Chapter) -> String? {
        if let p = pos, c.id == p.chapterId, !store.read.contains(c.id) { return "Continue · page \(p.page + 1) of \(p.total)" }
        if c.id == nextId { return "Next" }
        return nil
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                HStack(alignment: .top, spacing: 14) {
                    Poster(url: manga.cover).frame(width: 120)
                    VStack(alignment: .leading, spacing: 10) {
                        Text(manga.title).font(.title3.bold())
                        HStack(spacing: 8) {
                            Button {
                                withAnimation(.smooth) { store.toggle(manga) }
                            } label: {
                                Label(store.inLibrary(manga) ? "In Library" : "Add to Library",
                                      systemImage: store.inLibrary(manga) ? "checkmark" : "plus")
                            }
                            .buttonStyle(.glass)
                            Menu {
                                Button("Download all") { downloadAll(chapters) }
                                Button("Download unread") { downloadAll(chapters.filter { !store.read.contains($0.id) }) }
                                if dl.count(for: manga) > 0 {
                                    Button("Remove downloads", role: .destructive) { dl.removeAll(manga) }
                                }
                            } label: { Image(systemName: "arrow.down.circle").padding(2) }
                            .buttonStyle(.glass)
                            .disabled(store.source(manga.sourceId) == nil)
                        }
                        if let r = resume {
                            Button { Task { await openChapter(r.chapter, page: r.page) } } label: {
                                Label(r.label, systemImage: "play.fill").lineLimit(1)
                            }
                            .buttonStyle(.glass)
                        }
                    }
                }
                if !shown.isEmpty {
                    Text(shown).font(.callout).foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity, alignment: Translator.isArabic(shown) ? .trailing : .leading)
                    if translating {
                        Text("Translating…").font(.caption2).foregroundStyle(.tertiary)
                    } else if translated {
                        Text("Translated to Arabic automatically").font(.caption2).foregroundStyle(.tertiary)
                    }
                }
                Text("\(chapters.count) chapters").font(.headline)
                if loading { ProgressView() }
                if onlyExternal {
                    Text("These chapters are hosted on the publisher's website and open in your browser.")
                        .font(.footnote).foregroundStyle(.secondary)
                }
                if !loading && chapters.isEmpty {
                    Text("No English or Arabic chapters are available for this title on this source.")
                        .font(.footnote).foregroundStyle(.secondary)
                }
                LazyVStack(spacing: 0) {
                    ForEach(ordered) { c in
                        if splitDL && c.id == ordered.first?.id {
                            sectionTitle("Downloaded")
                        }
                        if splitDL && c.id == firstOther {
                            sectionTitle("Not downloaded")
                        }
                        HStack(spacing: 0) {
                            Button { Task { await openChapter(c, page: startPage(c)) } } label: {
                                VStack(alignment: .leading, spacing: 3) {
                                    Text(c.name + (c.ext != nil ? "  ↗" : ""))
                                        .foregroundStyle(store.read.contains(c.id) ? Color.secondary : Color.primary)
                                        .multilineTextAlignment(.leading)
                                    if let t = tag(c) {
                                        Text(t).font(.caption.weight(.semibold)).foregroundStyle(.secondary)
                                    }
                                }
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .padding(.vertical, 14).contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                            dlButton(c)
                        }
                        Divider()
                    }
                }
            }
            .padding()
            .padding(.bottom, 90)
        }
        .navigationBarTitleDisplayMode(.inline)
        .task {
            var list: [Chapter] = []
            if let s = store.source(manga.sourceId) { list = (try? await s.chapters(manga)) ?? [] }
            if list.isEmpty { list = dl.chapters(for: manga) }
            // Publisher-hosted (external) chapters only show when nothing is readable in-app.
            let readable = list.filter { $0.ext == nil }
            chapters = (readable.isEmpty ? list : readable).sorted { $0.number > $1.number }
            onlyExternal = readable.isEmpty && !list.isEmpty
            loading = false
        }
        .task { await prepareDesc() }
        .fullScreenCover(item: $reading) { r in
            ReaderView(manga: manga, chapters: r.chapters, index: r.index, pages: r.pages, page: r.page)
                .environment(store).environment(dl)
        }
        .alert("Error", isPresented: Binding(get: { msg != nil }, set: { if !$0 { msg = nil } })) {
            Button("OK") {}
        } message: { Text(msg ?? "") }
        .onChange(of: dl.error) { _, e in if let e { msg = e; dl.error = nil } }
    }

    func prepareDesc() async {
        var raw = manga.desc
        if raw.isEmpty, let s = store.source(manga.sourceId), let d = await s.details(manga) { raw = d }
        let clean = Translator.clean(raw)
        shown = clean
        guard !clean.isEmpty, !Translator.isArabic(clean) else { return }
        if let c = Translator.cached(manga.id) { shown = c; translated = true; return }
        translating = true
        if let t = await Translator.toArabic(clean) {
            shown = t; translated = true; Translator.save(manga.id, t)
        }
        translating = false
    }

    func downloadAll(_ list: [Chapter]) {
        guard let s = store.source(manga.sourceId) else { return }
        let m = manga
        Task { await dl.getAll(m, list.reversed(), s) }
    }

    @ViewBuilder func dlButton(_ c: Chapter) -> some View {
        if c.ext != nil {
            Color.clear.frame(width: 44, height: 44)
        } else if dl.has(c) {
            Image(systemName: "checkmark.circle.fill").foregroundStyle(.secondary).frame(width: 44, height: 44)
                .contextMenu { Button("Remove download", role: .destructive) { dl.remove(c) } }
        } else if let p = dl.progress[c.id] {
            ProgressView(value: p).progressViewStyle(.circular).frame(width: 44, height: 44)
        } else {
            Button {
                if let s = store.source(manga.sourceId) { let m = manga; Task { await dl.get(m, c, s) } }
            } label: {
                Image(systemName: "arrow.down.circle").foregroundStyle(.secondary).frame(width: 44, height: 44)
            }
            .buttonStyle(.plain)
            .disabled(store.source(manga.sourceId) == nil)
        }
    }

    func openChapter(_ c: Chapter, page: Int = 0) async {
        if let e = c.ext, let u = URL(string: e) { store.markRead(c); openURL(u); return }
        var pages: [String]
        if let local = dl.pages(c) {
            pages = local
        } else {
            guard let s = store.source(manga.sourceId) else { msg = "Source not installed."; return }
            do { pages = try await s.pages(c) } catch { msg = error.localizedDescription; return }
        }
        if pages.isEmpty { msg = "This chapter has no pages."; return }
        let list = asc
        guard let idx = list.firstIndex(where: { $0.id == c.id }) else { return }
        reading = Reading(chapters: list, index: idx, pages: pages, page: page)
    }
}
