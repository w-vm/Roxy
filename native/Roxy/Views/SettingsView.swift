import SwiftUI

struct SettingsView: View {
    @Environment(Store.self) var store
    @Environment(Auth.self) var auth
    @Environment(Downloads.self) var dl
    @AppStorage("appearance") private var appearance = "dark"
    @AppStorage("novelFont") private var novelFont = "serif"
    @AppStorage("novelSize") private var novelSize = 20

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 16) {
                    accountCard
                    Card {
                        HStack {
                            Text("Appearance").font(.system(size: 15, weight: .medium))
                            Spacer()
                            Segment(value: $appearance, options: [("dark", "Dark"), ("light", "Light")])
                        }
                        .padding(.leading, 18).padding(.trailing, 10).padding(.vertical, 10)
                    }
                    Card {
                        NavigationLink { SourcesView() } label: {
                            row("Sources", "\(store.installed.count) active")
                        }
                        Divider().padding(.leading, 16)
                        NavigationLink { NovelReadingView() } label: {
                            row("Novel reading", "\(novelFont == "serif" ? "Serif" : "Sans") · \(novelSize)")
                        }
                        Divider().padding(.leading, 16)
                        NavigationLink { DownloadsView() } label: {
                            let n = dl.titles.count
                            row("Downloads", "\(n) \(n == 1 ? "title" : "titles")" + (dl.progress.isEmpty ? "" : " · active"))
                        }
                    }
                    .buttonStyle(.plain)
                    footer
                }
                .padding(.horizontal, 20).padding(.top, 4).padding(.bottom, 110)
            }
            .navigationTitle("Settings")
            .navigationDestination(for: Manga.self) { DetailView(manga: $0) }
        }
    }

    func row(_ label: String, _ value: String) -> some View {
        HStack(spacing: 12) {
            Text(label).font(.system(size: 15))
            Spacer()
            Text(value).font(.system(size: 13)).foregroundStyle(.secondary)
            Image(systemName: "chevron.right").font(.system(size: 13, weight: .semibold)).foregroundStyle(.secondary)
        }
        .padding(.horizontal, 16).frame(minHeight: 56).contentShape(Rectangle())
    }

    @ViewBuilder var accountCard: some View {
        Card {
            if let p = auth.profile {
                HStack(spacing: 14) {
                    ZStack {
                        Circle().fill(.white)
                        Text(p.initial).font(.system(size: 20, weight: .bold)).foregroundStyle(.black)
                        if let u = URL(string: p.photo), !p.photo.isEmpty {
                            AsyncImage(url: u) { i in i.image?.resizable().scaledToFill() }.clipShape(Circle())
                        }
                    }
                    .frame(width: 48, height: 48)
                    VStack(alignment: .leading, spacing: 3) {
                        Text(p.name.isEmpty ? p.email : p.name).font(.system(size: 16, weight: .semibold))
                        Text(auth.lastSync.map { "Synced · " + Self.rel.localizedString(for: $0, relativeTo: Date()) } ?? "Not synced yet")
                            .font(.system(size: 12)).foregroundStyle(.secondary)
                    }
                    Spacer()
                }
                .padding(14)
                Divider()
                Button { auth.signOut() } label: {
                    HStack { Text("Sign out").font(.system(size: 15)); Spacer() }
                        .padding(.horizontal, 16).frame(minHeight: 52).contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            } else {
                Button { Task { await auth.signIn(store) } } label: {
                    HStack(spacing: 14) {
                        ZStack {
                            Circle().fill(.quaternary)
                            if auth.busy { ProgressView() } else { Image(systemName: "person.fill").font(.system(size: 20)) }
                        }
                        .frame(width: 48, height: 48)
                        VStack(alignment: .leading, spacing: 3) {
                            Text("Sign in with Google").font(.system(size: 16, weight: .semibold))
                            Text("Sync your library and progress across devices")
                                .font(.system(size: 12)).foregroundStyle(.secondary).multilineTextAlignment(.leading)
                        }
                        Spacer()
                        Image(systemName: "chevron.right").font(.system(size: 13, weight: .semibold)).foregroundStyle(.secondary)
                    }
                    .padding(14).contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .disabled(auth.busy)
            }
            if let e = auth.error {
                Text(e).font(.system(size: 12)).foregroundStyle(.red).padding(.horizontal, 16).padding(.bottom, 12)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
    }

    static let rel: RelativeDateTimeFormatter = {
        let f = RelativeDateTimeFormatter(); f.locale = Locale(identifier: "en_US"); f.unitsStyle = .short; return f
    }()

    var footer: some View {
        let info = Bundle.main.infoDictionary
        let v = info?["CFBundleShortVersionString"] as? String ?? "0.1.0"
        let b = info?["CFBundleVersion"] as? String ?? "1"
        let f = DateFormatter(); f.locale = Locale(identifier: "en_US"); f.dateFormat = "MMM d, yyyy"
        let built = (try? Bundle.main.executableURL?.resourceValues(forKeys: [.contentModificationDateKey]))?.contentModificationDate ?? Date()
        return VStack(spacing: 12) {
            Link(destination: URL(string: "https://instagram.com/wvm")!) {
                HStack(spacing: 8) {
                    Text("Made by").foregroundStyle(.secondary)
                    Text("wvm").fontWeight(.semibold).underline(true, pattern: .solid)
                    ZStack {
                        Circle().fill(.quaternary)
                        Text("W").font(.system(size: 13, weight: .bold))
                        AsyncImage(url: URL(string: "https://github.com/w-vm.png")) { i in i.image?.resizable().scaledToFill() }
                    }
                    .frame(width: 28, height: 28).clipShape(Circle())
                    .overlay(Circle().stroke(.quaternary, lineWidth: 1))
                }
                .font(.system(size: 14)).foregroundStyle(.primary).frame(minHeight: 44)
            }
            VStack(spacing: 4) {
                Text("Version \(v) · Build \(b)")
                Text("Updated \(f.string(from: built))")
                Text("Beta channel")
            }
            .font(.system(size: 12)).foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity).padding(.top, 14)
    }
}

struct NovelReadingView: View {
    @AppStorage("novelFont") private var font = "serif"
    @AppStorage("novelSize") private var size = 20

    var body: some View {
        ScrollView {
            VStack(spacing: 16) {
                Card {
                    HStack {
                        Text("Font").font(.system(size: 15, weight: .medium))
                        Spacer()
                        Segment(value: $font, options: [("serif", "Serif"), ("sans", "Sans")])
                    }
                    .padding(.leading, 18).padding(.trailing, 10).padding(.vertical, 10)
                    Divider().padding(.leading, 16)
                    Stepper(value: $size, in: 14...32) {
                        Text("Size · \(size)").font(.system(size: 15, weight: .medium))
                    }
                    .padding(.horizontal, 18).frame(minHeight: 56)
                }
                Card {
                    Text("The night was quiet, and the road ahead was long. She closed the book, listened to the rain, and began again.")
                        .font(.system(size: CGFloat(size), design: font == "serif" ? .serif : .default))
                        .padding(18).frame(maxWidth: .infinity, alignment: .leading)
                }
            }
            .padding(.horizontal, 20)
        }
        .navigationTitle("Novel reading")
    }
}

struct DownloadsView: View {
    @Environment(Downloads.self) var dl

    var body: some View {
        List {
            if dl.titles.isEmpty {
                Text("Nothing downloaded yet. Tap the arrow next to a chapter to save it for offline reading.")
                    .foregroundStyle(.secondary)
            }
            ForEach(dl.titles) { m in
                NavigationLink(value: m) {
                    VStack(alignment: .leading, spacing: 3) {
                        Text(m.title).lineLimit(2)
                        Text("\(dl.count(for: m)) chapters").font(.caption).foregroundStyle(.secondary)
                    }
                }
                .swipeActions { Button("Remove", role: .destructive) { dl.removeAll(m) } }
            }
        }
        .navigationTitle("Downloads")
    }
}

struct SourcesView: View {
    @Environment(Store.self) var store
    @State private var adding = false
    @State private var url = ""

    var body: some View {
        List {
            Section("Installed") {
                if store.installed.isEmpty {
                    Text("No sources enabled. Open a repository below and add the ones you want (MangaDex is in the Roxy catalog).")
                        .font(.footnote).foregroundStyle(.secondary)
                }
                ForEach(store.installed) { s in
                    VStack(alignment: .leading) {
                        Text(s.name)
                        Text("\(s.lang) · \(s.type)").font(.caption).foregroundStyle(.secondary)
                    }
                    .swipeActions { Button("Remove", role: .destructive) { store.uninstall(s) } }
                }
            }
            Section("Repositories") {
                ForEach(store.repos, id: \.self) { r in
                    NavigationLink { RepoView(url: r) } label: {
                        Text(r).font(.footnote).lineLimit(1)
                    }
                    .swipeActions { Button("Remove", role: .destructive) { store.removeRepo(r) } }
                }
                Button("Add repository") { adding = true }
            }
        }
        .navigationTitle("Sources")
        .alert("Add repository", isPresented: $adding) {
            TextField("https://…/index.json", text: $url).textInputAutocapitalization(.never).autocorrectionDisabled()
            Button("Add") { store.addRepo(url.trimmingCharacters(in: .whitespacesAndNewlines)); url = "" }
            Button("Cancel", role: .cancel) {}
        }
    }
}

struct RepoView: View {
    @Environment(Store.self) var store
    let url: String
    @State private var index: RepoIndex?
    @State private var err: String?
    @State private var q = ""

    var shown: [SourceDef] {
        let all = (index?.sources ?? []).filter { $0.nsfw != true }
        let t = q.trimmingCharacters(in: .whitespaces).lowercased()
        return t.isEmpty ? all : all.filter { $0.name.lowercased().contains(t) || $0.lang.lowercased() == t }
    }

    var body: some View {
        List {
            if let err { Text(err).foregroundStyle(.secondary) }
            if index == nil && err == nil { ProgressView() }
            ForEach(shown) { s in
                HStack {
                    VStack(alignment: .leading) {
                        Text(s.name)
                        Text(s.type == "tachiyomi" ? "\(s.lang) · Android extension" : "\(s.lang) · \(s.type)")
                            .font(.caption).foregroundStyle(.secondary)
                    }
                    Spacer()
                    if store.installed.contains(where: { $0.id == s.id }) {
                        Image(systemName: "checkmark").foregroundStyle(.secondary)
                    } else {
                        Button("Add") { store.install(s) }.buttonStyle(.glass)
                    }
                }
            }
        }
        .searchable(text: $q, prompt: "Search sources")
        .navigationTitle(index?.name ?? "Repository")
        .task {
            do { index = try await store.fetchRepo(url) } catch { err = "Couldn't load this repository." }
        }
    }
}
