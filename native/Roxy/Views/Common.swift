import SwiftUI

enum ImageStore { static let cache = NSCache<NSString, UIImage>() }

/// The built-in server runs on an interpreter-only JVM; hundreds of parallel icon requests would swamp it.
actor ImageGate {
    static let shared = ImageGate()
    private var running = 0
    private var waiters: [CheckedContinuation<Void, Never>] = []
    func acquire() async {
        if running < 3 { running += 1; return }
        await withCheckedContinuation { waiters.append($0) }
    }
    func release() {
        if waiters.isEmpty { running -= 1 } else { waiters.removeFirst().resume() }
    }
}

/// Cached image loader (remote or file://). Unlike AsyncImage it retries and reports errors.
struct RemoteImage: View {
    let url: String
    var fill = false
    @State private var img: UIImage?
    @State private var failed: String?

    var body: some View {
        Group {
            if let img {
                if fill { Image(uiImage: img).resizable().scaledToFill() }
                else { Image(uiImage: img).resizable().scaledToFit() }
            } else if let failed {
                VStack(spacing: 6) {
                    Image(systemName: "exclamationmark.triangle").foregroundStyle(.secondary)
                    if !fill {
                        Text(failed).font(.caption2).foregroundStyle(.secondary).multilineTextAlignment(.center)
                        Button("Retry") { self.failed = nil; Task { await load() } }.buttonStyle(.bordered)
                    }
                }
                .frame(maxWidth: .infinity, minHeight: fill ? 0 : 220)
            } else {
                ProgressView().frame(maxWidth: .infinity, minHeight: fill ? 0 : 400)
            }
        }
        .task(id: url) { img = nil; failed = nil; await load() }
    }

    func load() async {
        if url.isEmpty { failed = ""; return }
        if let c = ImageStore.cache.object(forKey: url as NSString) { img = c; return }
        guard let u = URL(string: url) else { failed = "Bad URL"; return }
        if u.isFileURL {
            if let i = UIImage(contentsOfFile: u.path) { img = i } else { failed = "Missing file" }
            return
        }
        var last = ""
        let gated = url.hasPrefix("http://127.0.0.1")
        if gated { await ImageGate.shared.acquire() }
        defer { if gated { Task { await ImageGate.shared.release() } } }
        for attempt in 0..<3 {
            do {
                var r = URLRequest(url: u)
                r.timeoutInterval = 45
                let (d, resp) = try await URLSession.shared.data(for: r)
                if let h = resp as? HTTPURLResponse, h.statusCode != 200 {
                    throw NSError(domain: "img", code: h.statusCode, userInfo: [NSLocalizedDescriptionKey: "HTTP \(h.statusCode)"])
                }
                guard let i = UIImage(data: d) else { throw URLError(.cannotDecodeContentData) }
                ImageStore.cache.setObject(i, forKey: url as NSString)
                img = i
                return
            } catch {
                if Task.isCancelled { return }
                last = error.localizedDescription
                try? await Task.sleep(nanoseconds: UInt64(attempt + 1) * 600_000_000)
            }
        }
        failed = last
    }
}

struct Poster: View {
    let url: String
    var body: some View {
        Color.clear
            .aspectRatio(2 / 3, contentMode: .fit)
            .overlay { RemoteImage(url: url, fill: true).background(Color.gray.opacity(0.18)) }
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
                        Text(m.title).font(.caption).lineLimit(2, reservesSpace: true).foregroundStyle(.primary)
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

struct PageImage: View {
    let url: String
    var body: some View { RemoteImage(url: url) }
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
                .lineLimit(1)
                .padding(.horizontal, 14).frame(height: 34)
                .foregroundStyle(on ? Color(.systemBackground) : Color.primary)
                .background(Capsule().fill(on ? Color.primary : Color.clear))
                .glassEffect(.regular, in: Capsule())
        }
        .buttonStyle(.plain)
    }
}
