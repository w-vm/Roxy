import SwiftUI

struct ReaderSeg: Identifiable {
    let index: Int
    let chapter: Chapter
    let pages: [String]
    var id: Int { index }
}

struct ReaderRow: Identifiable {
    let id: String
    let seg: Int
    let page: Int      // -1 = end-of-chapter footer
    let url: String
}

struct ReadMode: Identifiable {
    let id: String
    let title: String
    let icon: String
}

private let readModes: [ReadMode] = [
    ReadMode(id: "vertical", title: "Vertical", icon: "arrow.up.and.down"),
    ReadMode(id: "infinite", title: "Infinite scroll", icon: "infinity"),
    ReadMode(id: "ltr", title: "Left to right", icon: "arrow.right"),
    ReadMode(id: "rtl", title: "Right to left", icon: "arrow.left"),
]

struct ReaderView: View {
    @Environment(Store.self) var store
    @Environment(Downloads.self) var dl
    @Environment(\.dismiss) var dismiss
    let manga: Manga
    let chapters: [Chapter]          // readable chapters, oldest first
    @AppStorage("readMode") private var mode = "vertical"
    @State private var segs: [ReaderSeg]
    @State private var curIndex: Int
    @State private var curPage: Int
    @State private var pos: String?
    @State private var sel: Int
    @State private var bars = true
    @State private var busy = false
    @State private var msg: String?

    init(manga: Manga, chapters: [Chapter], index: Int, pages: [String], page: Int) {
        self.manga = manga
        self.chapters = chapters
        let p = max(0, min(page, max(0, pages.count - 1)))
        _segs = State(initialValue: [ReaderSeg(index: index, chapter: chapters[index], pages: pages)])
        _curIndex = State(initialValue: index)
        _curPage = State(initialValue: p)
        _sel = State(initialValue: p)
        _pos = State<String?>(initialValue: "\(index)-\(p)")
    }

    private var seg: ReaderSeg { segs.first { $0.index == curIndex } ?? segs[0] }
    private var total: Int { seg.pages.count }
    private var paged: Bool { mode == "ltr" || mode == "rtl" }
    private func pid(_ i: Int, _ p: Int) -> String { "\(i)-\(p)" }

    private var rows: [ReaderRow] {
        var out: [ReaderRow] = []
        for s in segs {
            for (i, u) in s.pages.enumerated() {
                out.append(ReaderRow(id: "\(s.index)-\(i)", seg: s.index, page: i, url: u))
            }
            out.append(ReaderRow(id: "end-\(s.index)", seg: s.index, page: -1, url: ""))
        }
        return out
    }

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()
            if paged { pagedView } else { scrollView }
            overlay
        }
        .animation(.smooth, value: bars)
        .statusBarHidden(!bars)
        .preferredColorScheme(.dark)
        .onChange(of: mode) { _, m in modeChanged(m) }
        .alert("Reader", isPresented: Binding(get: { msg != nil }, set: { if !$0 { msg = nil } })) {
            Button("OK") {}
        } message: { Text(msg ?? "") }
    }

    // MARK: vertical / infinite

    private var scrollView: some View {
        ScrollView {
            LazyVStack(spacing: 0) {
                ForEach(rows) { r in
                    if r.page >= 0 {
                        PageImage(url: r.url)
                    } else {
                        footer(r.seg)
                    }
                }
            }
            .scrollTargetLayout()
        }
        .scrollPosition(id: $pos)
        .ignoresSafeArea()
        .onTapGesture { bars.toggle() }
        .onChange(of: pos) { _, p in scrolled(p) }
    }

    // MARK: paged (left to right / right to left)

    private var pagedView: some View {
        let s = seg
        let n = s.pages.count
        return TabView(selection: $sel) {
            ForEach(0..<n, id: \.self) { i in
                RemoteImage(url: s.pages[i])
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .tag(i)
            }
            footer(s.index).tag(n)
        }
        .id(s.index)
        .tabViewStyle(.page(indexDisplayMode: .never))
        .environment(\.layoutDirection, mode == "rtl" ? .rightToLeft : .leftToRight)
        .ignoresSafeArea()
        .onTapGesture { bars.toggle() }
        .onChange(of: sel) { _, v in
            if v < n { update(s.index, v) } else { finish(s.index) }
        }
    }

    // MARK: end-of-chapter card

    private func footer(_ i: Int) -> some View {
        let last = i >= chapters.count - 1
        let auto = mode == "infinite" && segs.contains { $0.index == i + 1 }
        return VStack(spacing: 14) {
            if last {
                Text("You're all caught up").font(.subheadline).foregroundStyle(.secondary)
            } else if auto {
                Text(chapters[i + 1].name).font(.footnote).foregroundStyle(.secondary)
            } else {
                Text("End of \(chapters[i].name)").font(.subheadline).foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                Button { Task { await go(i + 1) } } label: {
                    Label("Next chapter", systemImage: "chevron.right.2").padding(.horizontal, 8)
                }
                .buttonStyle(.glass)
            }
        }
        .padding(24)
        .frame(maxWidth: .infinity, minHeight: auto ? 90 : 220)
        .environment(\.layoutDirection, .leftToRight)
    }

    // MARK: controls

    @ViewBuilder private var overlay: some View {
        if bars {
            VStack {
                HStack(spacing: 10) {
                    Button { dismiss() } label: { Image(systemName: "chevron.left").padding(6) }
                        .buttonStyle(.glass).buttonBorderShape(.circle)
                    VStack(alignment: .leading, spacing: 1) {
                        Text(manga.title).font(.footnote.weight(.semibold)).lineLimit(1)
                        Text(seg.chapter.name).font(.caption2).foregroundStyle(.secondary).lineLimit(1)
                    }
                    .padding(.horizontal, 14).padding(.vertical, 8)
                    .glassEffect(.regular, in: Capsule())
                    Spacer()
                }
                .padding(.horizontal).padding(.top, 6)
                Spacer()
                bottomBar.padding(.horizontal).padding(.bottom, 10)
            }
            .transition(.opacity)
        }
    }

    private var bottomBar: some View {
        HStack(spacing: 8) {
            Button { Task { await go(curIndex - 1) } } label: { Image(systemName: "chevron.left.2").padding(4) }
                .buttonStyle(.glass).buttonBorderShape(.circle)
                .disabled(curIndex <= 0)
            Spacer(minLength: 0)
            Menu {
                Picker("Reading mode", selection: $mode) {
                    ForEach(readModes) { m in
                        Label(m.title, systemImage: m.icon).tag(m.id)
                    }
                }
            } label: {
                HStack(spacing: 8) {
                    Image(systemName: readModes.first { $0.id == mode }?.icon ?? "book")
                    Text("\(curPage + 1) / \(total)").font(.footnote.monospacedDigit())
                }
                .padding(.horizontal, 14).padding(.vertical, 10)
            }
            .buttonStyle(.glass)
            Spacer(minLength: 0)
            Button { Task { await go(curIndex + 1) } } label: { Image(systemName: "chevron.right.2").padding(4) }
                .buttonStyle(.glass).buttonBorderShape(.circle)
                .disabled(curIndex >= chapters.count - 1)
        }
    }

    // MARK: progress + chapter loading

    private func scrolled(_ p: String?) {
        guard let p else { return }
        if p.hasPrefix("end-") {
            if let i = Int(p.dropFirst(4)) { finish(i) }
            return
        }
        let parts = p.split(separator: "-")
        guard parts.count == 2, let i = Int(parts[0]), let j = Int(parts[1]) else { return }
        update(i, j)
        if mode == "infinite", let last = segs.last, i == last.index, j >= last.pages.count - 3 {
            Task { await appendNext() }
        }
    }

    private func update(_ i: Int, _ j: Int) {
        guard i < chapters.count, let s = segs.first(where: { $0.index == i }) else { return }
        let changed = i != curIndex
        curIndex = i
        curPage = j
        store.setProgress(manga, s.chapter, page: j, total: s.pages.count, bump: changed)
        if j >= s.pages.count - 1 { finish(i) }
    }

    private func finish(_ i: Int) {
        guard i < chapters.count else { return }
        let c = chapters[i]
        if !store.read.contains(c.id) { store.markRead(c) }
    }

    private func pagesFor(_ c: Chapter) async throws -> [String] {
        if let l = dl.pages(c) { return l }
        guard let s = store.source(manga.sourceId) else {
            throw NSError(domain: "Reader", code: 0, userInfo: [NSLocalizedDescriptionKey: "Source not installed."])
        }
        return try await s.pages(c)
    }

    private func go(_ i: Int, page: Int = 0) async {
        guard i >= 0, i < chapters.count, !busy else { return }
        busy = true
        defer { busy = false }
        if i > curIndex { finish(curIndex) }
        do {
            let p = try await pagesFor(chapters[i])
            if p.isEmpty { msg = "This chapter has no pages."; return }
            let pg = max(0, min(page, p.count - 1))
            segs = [ReaderSeg(index: i, chapter: chapters[i], pages: p)]
            curIndex = i
            curPage = pg
            sel = pg
            pos = pid(i, pg)
            store.setProgress(manga, chapters[i], page: pg, total: p.count, bump: true)
        } catch {
            msg = error.localizedDescription
        }
    }

    private func appendNext() async {
        guard let last = segs.last, last.index + 1 < chapters.count, !busy else { return }
        busy = true
        defer { busy = false }
        let i = last.index + 1
        if let p = try? await pagesFor(chapters[i]), !p.isEmpty {
            segs.append(ReaderSeg(index: i, chapter: chapters[i], pages: p))
        }
    }

    private func modeChanged(_ m: String) {
        if m == "ltr" || m == "rtl" {
            sel = min(curPage, max(0, total - 1))
        } else {
            if m == "vertical", let s = segs.first(where: { $0.index == curIndex }) { segs = [s] }
            pos = pid(curIndex, curPage)
        }
    }
}
