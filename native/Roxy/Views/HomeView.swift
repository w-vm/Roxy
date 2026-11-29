import SwiftUI

struct HomeView: View {
    @Environment(Store.self) var store
    @State private var items: [Manga] = []
    @State private var page = 0
    @State private var more = true
    @State private var epoch = 0
    @State private var query = ""
    @State private var submitted = ""
    @State private var searchOn = false
    @State private var filter = Filter()
    @State private var loading = false
    @State private var err: String?

    var activeId: String? {
        store.installed.contains { $0.id == store.currentSource } ? store.currentSource : store.installed.first?.id
    }
    var source: MangaSource? { activeId.flatMap { store.source($0) } }
    var key: String {
        "\(activeId ?? "")|\(filter.kind)|\(filter.tags.sorted())|\(submitted)|\(store.installed.count)"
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
                if let s = source { chips(s) }
                if let err { Text(err).foregroundStyle(.secondary).padding() }
                MangaGrid(items: items) { m in
                    if items.suffix(8).contains(where: { $0.id == m.id }) { Task { await loadMore() } }
                }
                if loading { ProgressView().padding() }
                Color.clear.frame(height: 90)
            }
            .navigationTitle(store.installed.first { $0.id == activeId }?.name ?? "Home")
            .searchable(text: $query, isPresented: $searchOn,
                        placement: .navigationBarDrawer(displayMode: .automatic), prompt: "Search")
            .onSubmit(of: .search) { submitted = query.trimmingCharacters(in: .whitespaces) }
            .onChange(of: searchOn) { _, on in
                if !on { query = ""; submitted = "" }
            }
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button { searchOn.toggle() } label: { Image(systemName: "magnifyingglass") }
                        .disabled(store.installed.isEmpty)
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Menu {
                        ForEach(store.installed) { s in
                            Button(s.name) { store.currentSource = s.id; store.save(bump: false); filter = Filter() }
                        }
                    } label: { Image(systemName: "books.vertical") }
                    .disabled(store.installed.isEmpty)
                }
            }
            .navigationDestination(for: Manga.self) { DetailView(manga: $0) }
            .task(id: key) { await reset() }
        }
    }

    func chips(_ s: MangaSource) -> some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(s.kinds, id: \.0) { k in
                    Chip(label: k.1, on: filter.kind == k.0) { filter.kind = k.0 }
                }
                Rectangle().fill(.quaternary).frame(width: 1, height: 20)
                ForEach(s.genres, id: \.self) { g in
                    Chip(label: g, on: filter.tags.contains(g)) {
                        if filter.tags.contains(g) { filter.tags.remove(g) } else { filter.tags.insert(g) }
                    }
                }
            }
            .padding(.horizontal)
        }
        .padding(.bottom, 12)
    }

    func reset() async {
        epoch += 1
        items = []; page = 0; more = true; err = nil; loading = false
        await loadMore()
    }

    func loadMore() async {
        guard !loading, more, let id = activeId, let def = store.installed.first(where: { $0.id == id }) else { return }
        guard let src = store.source(id) else {
            err = def.type == "tachiyomi"
                ? "\(def.name) is an Android extension (APK). iOS can't run these directly; use a native source such as MangaDex."
                : "This source type isn't supported yet."
            return
        }
        let ep = epoch
        loading = true
        do {
            let r = try await src.list(page: page, query: submitted, filter: filter)
            guard ep == epoch else { return }
            let have = Set(items.map(\.id))
            items += r.filter { !have.contains($0.id) }
            page += 1
            more = r.count >= 20
        } catch {
            if ep == epoch, !(error is CancellationError) { err = error.localizedDescription }
        }
        if ep == epoch { loading = false }
    }
}
