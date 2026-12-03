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
    @State private var tagsOpen = false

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
                if loading {
                    VStack(spacing: 8) {
                        ProgressView()
                        if LocalEngine.shared.state == .starting {
                            Text("Starting the built-in engine…").font(.footnote).foregroundStyle(.secondary)
                        }
                    }.padding()
                }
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

    @ViewBuilder func chips(_ s: MangaSource) -> some View {
        if !s.kinds.isEmpty || !s.genres.isEmpty {
            HStack(spacing: 8) {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 6) {
                        ForEach(s.kinds, id: \.0) { k in
                            Chip(label: k.1, on: filter.kind == k.0) { filter.kind = k.0 }
                        }
                    }
                    .padding(.vertical, 2)
                }
                if !s.genres.isEmpty {
                    Button { tagsOpen = true } label: {
                        HStack(spacing: 6) {
                            Image(systemName: "tag")
                            if !filter.tags.isEmpty { Text("\(filter.tags.count)").font(.system(size: 13, weight: .bold)) }
                        }
                        .padding(.horizontal, 12).frame(height: 34)
                        .glassEffect(.regular, in: Capsule())
                    }
                    .buttonStyle(.plain)
                    .fixedSize()
                }
            }
            .padding(.horizontal, 12).padding(.bottom, 12)
            .sheet(isPresented: $tagsOpen) { TagsSheet(genres: s.genres, selected: $filter.tags) }
        }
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
                ? "\(def.name) is an Android extension (APK). iOS can't run these directly. Add your Suwayomi server in Settings › Sources to use them."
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
            if page == 0 && r.isEmpty && err == nil {
                err = "This source returned no results. It may be blocked, need a login, or be protected by Cloudflare."
            }
            page += 1
            more = r.count >= 20
        } catch {
            if ep == epoch, !(error is CancellationError) { err = error.localizedDescription }
        }
        if ep == epoch { loading = false }
    }
}

struct TagsSheet: View {
    let genres: [String]
    @Binding var selected: Set<String>
    @Environment(\.dismiss) var dismiss
    var body: some View {
        NavigationStack {
            List(genres, id: \.self) { g in
                Button {
                    if selected.contains(g) { selected.remove(g) } else { selected.insert(g) }
                } label: {
                    HStack {
                        Text(g).foregroundStyle(.primary)
                        Spacer()
                        if selected.contains(g) { Image(systemName: "checkmark").foregroundStyle(.primary) }
                    }
                }
            }
            .navigationTitle("Tags")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Clear") { selected = [] } }
                ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } }
            }
        }
        .presentationDetents([.medium, .large])
    }
}
