import SwiftUI

struct HomeView: View {
    @Environment(Store.self) var store
    @State private var items: [Manga] = []
    @State private var query = ""
    @State private var loading = false
    @State private var err: String?

    var body: some View {
        NavigationStack {
            ScrollView {
                if let err { Text(err).foregroundStyle(.secondary).padding() }
                MangaGrid(items: items)
                if loading { ProgressView().padding() }
            }
            .navigationTitle(store.installed.first { $0.id == store.currentSource }?.name ?? "Home")
            .searchable(text: $query, prompt: "Search")
            .onSubmit(of: .search) { Task { await load() } }
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Menu {
                        ForEach(store.installed) { s in
                            Button(s.name) { store.currentSource = s.id; Task { await load() } }
                        }
                    } label: { Image(systemName: "books.vertical") }
                }
            }
            .navigationDestination(for: Manga.self) { DetailView(manga: $0) }
            .task { await load() }
        }
    }

    func load() async {
        guard let src = store.source(store.currentSource) else {
            err = "This source type isn't supported yet."; items = []; return
        }
        loading = true; err = nil
        do {
            items = query.trimmingCharacters(in: .whitespaces).isEmpty
                ? try await src.popular(page: 0) : try await src.search(query)
        } catch { err = error.localizedDescription }
        loading = false
    }
}
