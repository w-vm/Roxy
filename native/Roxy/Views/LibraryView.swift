import SwiftUI

struct LibraryView: View {
    @Environment(Store.self) var store
    @AppStorage("libRows") private var rows = false

    var body: some View {
        NavigationStack {
            ScrollView {
                if store.library.isEmpty {
                    ContentUnavailableView("Library is empty", systemImage: "books.vertical",
                        description: Text("Add titles from Home."))
                } else if rows {
                    LazyVStack(spacing: 10) {
                        ForEach(store.library) { m in
                            NavigationLink(value: m) {
                                HStack(spacing: 12) {
                                    Poster(url: m.cover).frame(width: 56)
                                    Text(m.title).foregroundStyle(.primary).lineLimit(2)
                                    Spacer()
                                }
                                .padding(10)
                                .glassEffect(.regular, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
                            }
                            .buttonStyle(.plain)
                        }
                    }.padding(.horizontal)
                } else {
                    MangaGrid(items: store.library)
                }
            }
            .navigationTitle("Library")
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button { withAnimation(.smooth) { rows.toggle() } } label: {
                        Image(systemName: rows ? "square.grid.2x2" : "list.bullet")
                    }
                }
            }
            .navigationDestination(for: Manga.self) { DetailView(manga: $0) }
        }
    }
}
