import SwiftUI

struct DetailView: View {
    @Environment(Store.self) var store
    let manga: Manga
    @State private var chapters: [Chapter] = []
    @State private var pages: [String] = []
    @State private var open: Chapter?
    @State private var loading = true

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
                    }
                }
                Text(manga.desc).font(.callout).foregroundStyle(.secondary)
                Text("\(chapters.count) chapters").font(.headline)
                if loading { ProgressView() }
                LazyVStack(spacing: 0) {
                    ForEach(chapters.reversed()) { c in
                        Button { Task { await openChapter(c) } } label: {
                            HStack {
                                Text(c.name).foregroundStyle(store.read.contains(c.id) ? .secondary : .primary)
                                Spacer()
                            }
                            .padding(.vertical, 12)
                        }
                        Divider()
                    }
                }
            }
            .padding()
        }
        .navigationBarTitleDisplayMode(.inline)
        .task {
            if let s = store.source(manga.sourceId) { chapters = (try? await s.chapters(manga)) ?? [] }
            loading = false
        }
        .fullScreenCover(item: $open) { c in ReaderView(chapter: c, pages: pages) }
    }

    func openChapter(_ c: Chapter) async {
        guard let s = store.source(manga.sourceId) else { return }
        pages = (try? await s.pages(c)) ?? []
        store.markRead(c)
        open = c
    }
}
