import SwiftUI

struct HomeView: View {
    @Environment(Store.self) var store
    @State private var items: [Manga] = []
    @State private var query = ""
    @State private var searchOn = false
    @State private var loading = false
    @State private var err: String?

    var activeId: String? {
        store.installed.contains { $0.id == store.currentSource } ? store.currentSource : store.installed.first?.id
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                if store.installed.isEmpty {
                    ContentUnavailableView {
                        Label("No sources", systemImage: "books.vertical")
                    } description: {
                        Text("Add a source from Settings › Sources to see titles here.")
                    } actions: {
                        Button("Open Sources") { store.tab = 2 }.buttonStyle(.glass)
                    }
                    .padding(.top, 60)
                }
                if let err { Text(err).foregroundStyle(.secondary).padding() }
                MangaGrid(items: items)
                if loading { ProgressView().padding() }
            }
            .navigationTitle(store.installed.first { $0.id == activeId }?.name ?? "Home")
            .searchable(text: $query, isPresented: $searchOn,
                        placement: .navigationBarDrawer(displayMode: .automatic), prompt: "Search")
            .onSubmit(of: .search) { Task { await load() } }
            .onChange(of: searchOn) { _, on in
                if !on && !query.isEmpty { query = ""; Task { await load() } }
            }
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button { searchOn.toggle() } label: { Image(systemName: "magnifyingglass") }
                        .disabled(store.installed.isEmpty)
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Menu {
                        ForEach(store.installed) { s in
                            Button(s.name) { store.currentSource = s.id; store.save(bump: false); Task { await load() } }
                        }
                    } label: { Image(systemName: "books.vertical") }
                    .disabled(store.installed.isEmpty)
                }
            }
            .navigationDestination(for: Manga.self) { DetailView(manga: $0) }
            .task(id: store.installed.map(\.id)) { await load() }
        }
    }

    func load() async {
        guard let id = activeId, let def = store.installed.first(where: { $0.id == id }) else {
            items = []; err = nil; return
        }
        guard let src = store.source(id) else {
            err = def.type == "tachiyomi"
                ? "\(def.name) is an Android extension (APK). iOS can't run these directly; use a native source such as MangaDex."
                : "This source type isn't supported yet."
            items = []; return
        }
        loading = true; err = nil
        do {
            items = query.trimmingCharacters(in: .whitespaces).isEmpty
                ? try await src.popular(page: 0) : try await src.search(query)
        } catch { err = error.localizedDescription }
        loading = false
    }
}
