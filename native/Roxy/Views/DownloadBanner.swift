import SwiftUI

struct DownloadBanner: View {
    @Environment(Downloads.self) var dl

    var body: some View {
        Group {
            if dl.active && !dl.hidden {
                VStack(alignment: .leading, spacing: 8) {
                    HStack {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Downloading · \(Int(dl.pct * 100))%").font(.footnote.weight(.semibold))
                            Text(dl.jobTitle + " · " + dl.jobChapter).font(.caption2).foregroundStyle(.secondary).lineLimit(1)
                        }
                        Spacer()
                        Button { withAnimation(.smooth) { dl.hidden = true } } label: {
                            Image(systemName: "chevron.up").font(.footnote.weight(.bold)).padding(6)
                        }
                        .buttonStyle(.plain)
                    }
                    ProgressView(value: dl.pct).tint(.primary)
                }
                .padding(14)
                .glassEffect(.regular, in: RoundedRectangle(cornerRadius: 22))
                .padding(.horizontal, 16)
                .gesture(DragGesture().onEnded { if $0.translation.height < -12 { withAnimation(.smooth) { dl.hidden = true } } })
                .transition(.move(edge: .top).combined(with: .opacity))
            } else if let f = dl.finished {
                Label(f, systemImage: "checkmark.circle.fill").font(.footnote.weight(.semibold))
                    .padding(.horizontal, 16).padding(.vertical, 10)
                    .glassEffect(.regular, in: Capsule())
                    .transition(.move(edge: .top).combined(with: .opacity))
            }
        }
        .animation(.smooth, value: dl.active)
        .animation(.smooth, value: dl.hidden)
        .animation(.smooth, value: dl.finished)
    }
}
