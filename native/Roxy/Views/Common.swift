import SwiftUI

struct Poster: View {
    let url: String
    var body: some View {
        AsyncImage(url: URL(string: url)) { p in
            switch p {
            case .success(let i): i.resizable().scaledToFill()
            default: Rectangle().fill(.quaternary)
            }
        }
        .aspectRatio(2/3, contentMode: .fit)
        .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
    }
}

struct MangaGrid: View {
    let items: [Manga]
    var body: some View {
        LazyVGrid(columns: [GridItem(.adaptive(minimum: 104), spacing: 12)], spacing: 16) {
            ForEach(items) { m in
                NavigationLink(value: m) {
                    VStack(alignment: .leading, spacing: 6) {
                        Poster(url: m.cover)
                        Text(m.title).font(.caption).lineLimit(2).foregroundStyle(.primary)
                            .multilineTextAlignment(.leading)
                    }
                }
                .buttonStyle(.plain)
            }
        }
        .padding(.horizontal)
    }
}
