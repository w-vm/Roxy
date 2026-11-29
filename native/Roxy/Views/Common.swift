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
    var onAppearItem: ((Manga) -> Void)? = nil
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
                .onAppear { onAppearItem?(m) }
            }
        }
        .padding(.horizontal)
    }
}

/// Page image that works for both remote URLs and downloaded (file://) pages.
struct PageImage: View {
    let url: String
    var body: some View {
        if let u = URL(string: url), u.isFileURL, let img = UIImage(contentsOfFile: u.path) {
            Image(uiImage: img).resizable().scaledToFit()
        } else {
            AsyncImage(url: URL(string: url)) { ph in
                switch ph {
                case .success(let i): i.resizable().scaledToFit()
                default: Rectangle().fill(.gray.opacity(0.15)).aspectRatio(0.7, contentMode: .fit)
                    .overlay(ProgressView())
                }
            }
        }
    }
}

struct Card<Content: View>: View {
    @ViewBuilder var content: Content
    var body: some View {
        VStack(spacing: 0) { content }
            .frame(maxWidth: .infinity)
            .glassEffect(.regular, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
    }
}

struct Segment: View {
    @Binding var value: String
    let options: [(String, String)]
    @Namespace private var ns
    var body: some View {
        HStack(spacing: 0) {
            ForEach(options, id: \.0) { o in
                Button { withAnimation(.smooth) { value = o.0 } } label: {
                    Text(o.1).font(.system(size: 14, weight: .semibold))
                        .frame(maxWidth: .infinity).frame(height: 40)
                        .background {
                            if value == o.0 {
                                Capsule().fill(.primary.opacity(0.16)).matchedGeometryEffect(id: "seg", in: ns)
                            }
                        }
                        .contentShape(Capsule())
                }
                .buttonStyle(.plain)
            }
        }
        .padding(4).frame(width: 190)
        .glassEffect(.regular, in: Capsule())
    }
}

struct Chip: View {
    let label: String
    let on: Bool
    let action: () -> Void
    var body: some View {
        Button(action: action) {
            Text(label).font(.system(size: 13, weight: .semibold))
                .padding(.horizontal, 14).frame(height: 34)
                .foregroundStyle(on ? Color(.systemBackground) : Color.primary)
                .background(Capsule().fill(on ? Color.primary : Color.clear))
                .glassEffect(.regular, in: Capsule())
        }
        .buttonStyle(.plain)
    }
}
