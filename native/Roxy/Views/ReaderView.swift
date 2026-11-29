import SwiftUI

struct ReaderView: View {
    @Environment(\.dismiss) var dismiss
    let chapter: Chapter
    let pages: [String]
    @State private var bars = true

    var body: some View {
        ZStack(alignment: .topLeading) {
            Color.black.ignoresSafeArea()
            ScrollView {
                LazyVStack(spacing: 0) {
                    ForEach(pages, id: \.self) { p in
                        AsyncImage(url: URL(string: p)) { ph in
                            switch ph {
                            case .success(let i): i.resizable().scaledToFit()
                            default: Rectangle().fill(.gray.opacity(0.15)).aspectRatio(0.7, contentMode: .fit)
                                .overlay(ProgressView())
                            }
                        }
                    }
                }
            }
            .ignoresSafeArea()
            .onTapGesture { withAnimation(.smooth) { bars.toggle() } }
            if bars {
                HStack {
                    Button { dismiss() } label: { Image(systemName: "chevron.left").padding(6) }
                        .buttonStyle(.glass).buttonBorderShape(.circle)
                    Text(chapter.name).font(.subheadline.weight(.medium)).padding(.horizontal, 14).padding(.vertical, 10)
                        .glassEffect()
                }
                .padding(.horizontal).padding(.top, 6)
                .transition(.opacity.combined(with: .move(edge: .top)))
            }
        }
        .statusBarHidden(!bars)
        .preferredColorScheme(.dark)
    }
}
