import SwiftUI

struct DetailView: View {
    @Environment(Store.self) var store
    @Environment(Downloads.self) var dl
    let manga: Manga
    @State private var chapters: [Chapter] = []
    @State private var pages: [String] = []
    @State private var open: Chapter?
    @State private var loading = true
    @State private var shown = ""
    @State private var translated = false

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                HStack(alignment: .top, spacing: 14) {
                    Poster(url: manga.cover).frame(width: 120)
                    VStack(alignment: .leading, spacing: 10) {
                        Text(manga.title).font(.title3.bold())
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
                        } label: {
                            Label(dl.progress.isEmpty ? "Download" : "Downloading…", systemImage: "arrow.down.circle")
                        }
                        .buttonStyle(.glass)
                        .disabled(store.source(manga.sourceId) == nil)
                    }
                }
                if !shown.isEmpty {
                    Text(shown).font(.callout).foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity, alignment: Translator.isArabic(shown) ? .trailing : .leading)
                    if translated {
                        Text("Translated to Arabic automatically").font(.caption2).foregroundStyle(.tertiary)
                    }
                }
                Text("\(chapters.count) chapters").font(.headline)
                if loading { ProgressView() }
                LazyVStack(spacing: 0) {
                    ForEach(chapters.reversed()) { c in
                        HStack(spacing: 0) {
                            Button { Task { await openChapter(c) } } label: {
                                HStack {
                                    Text(c.name).foregroundStyle(store.read.contains(c.id) ? .secondary : .primary)
                                    Spacer()
                                }
                                .padding(.vertical, 12).contentShape(Rectangle())
                            }
                            dlButton(c)
                        }
                        Divider()
                    }
                }
            }
            .padding()
        }
        .navigationBarTitleDisplayMode(.inline)
        .task {
            var list: [Chapter] = []
            if let s = store.source(manga.sourceId) { list = (try? await s.chapters(manga)) ?? [] }
            chapters = list.isEmpty ? dl.chapters(for: manga) : list
            loading = false
        }
        .task { await prepareDesc() }
        .fullScreenCover(item: $open) { c in ReaderView(chapter: c, pages: pages) }
    }

    func prepareDesc() async {
        shown = manga.desc
        guard !manga.desc.isEmpty, !Translator.isArabic(manga.desc) else { return }
        if let c = Translator.cached(manga.id) { shown = c; translated = true; return }
        if let t = await Translator.toArabic(manga.desc) {
            shown = t; translated = true; Translator.save(manga.id, t)
        }
    }

    func downloadAll(_ list: [Chapter]) {
        guard let s = store.source(manga.sourceId) else { return }
        let m = manga
        Task { await dl.getAll(m, list, s) }
    }

    @ViewBuilder func dlButton(_ c: Chapter) -> some View {
        if dl.has(c) {
            Image(systemName: "checkmark.circle.fill").foregroundStyle(.secondary).frame(width: 44, height: 44)
                .contextMenu { Button("Remove download", role: .destructive) { dl.remove(c) } }
        } else if let p = dl.progress[c.id] {
            ProgressView(value: p).progressViewStyle(.circular).frame(width: 44, height: 44)
        } else {
            Button {
                if let s = store.source(manga.sourceId) { let m = manga; Task { await dl.get(m, c, s) } }
            } label: {
                Image(systemName: "arrow.down.circle").frame(width: 44, height: 44)
            }
            .buttonStyle(.plain)
            .disabled(store.source(manga.sourceId) == nil)
        }
    }

    func openChapter(_ c: Chapter) async {
        if let local = dl.pages(c) {
            pages = local
        } else {
            guard let s = store.source(manga.sourceId) else { return }
            pages = (try? await s.pages(c)) ?? []
        }
        store.markRead(c)
        open = c
    }
}
