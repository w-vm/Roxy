import SwiftUI
import PhotosUI

struct SettingsView: View {
    @Environment(\.openURL) private var openURL
    @Environment(Store.self) var store
    @Environment(Auth.self) var auth
    @Environment(Downloads.self) var dl
    @AppStorage("appearance") private var appearance = "dark"
    @AppStorage("novelFont") private var novelFont = "serif"
    @AppStorage("novelSize") private var novelSize = 20
    @State private var editing = false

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
                        NavigationLink { ExtReposView() } label: {
                            row("Extension repositories", "Keiyoushi & more")
                        }
                        Divider().padding(.leading, 16)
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
                    EngineTestCard()
                    footer
                }
                .padding(.horizontal, 20).padding(.top, 4).padding(.bottom, 110)
            }
            .navigationTitle("Settings")
            .sheet(isPresented: $editing) { ProfileEditView() }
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
                Button { editing = true } label: {
                    HStack(spacing: 14) {
                        AvatarView(profile: p, size: 48)
                        VStack(alignment: .leading, spacing: 3) {
                            Text(p.display).font(.system(size: 16, weight: .semibold))
                            Text(auth.lastSync.map { "Synced · " + Self.rel.localizedString(for: $0, relativeTo: Date()) } ?? "Edit profile")
                                .font(.system(size: 12)).foregroundStyle(.secondary)
                        }
                        Spacer()
                        Image(systemName: "chevron.right").font(.system(size: 13, weight: .semibold)).foregroundStyle(.secondary)
                    }
                    .padding(14).contentShape(Rectangle())
                }
                .buttonStyle(.plain)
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
        return VStack(spacing: 8) {
            HStack(spacing: 5) {
                Text("Made by").foregroundStyle(.secondary)
                Text("wvm").underline().foregroundStyle(.primary)
                    .onTapGesture { openURL(URL(string: "https://instagram.com/wvm")!) }
                RemoteImage(url: "https://github.com/w-vm.png", fill: true)
                    .frame(width: 16, height: 16).clipShape(Circle())
            }
            .font(.system(size: 12))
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
    @State private var open: Manga?

    var body: some View {
        List {
            if dl.titles.isEmpty {
                Text("Nothing downloaded yet. Tap the arrow next to a chapter to save it for offline reading.")
                    .foregroundStyle(.secondary)
            }
            ForEach(dl.titles) { m in
                Button { open = m } label: {
                    HStack {
                        VStack(alignment: .leading, spacing: 3) {
                            Text(m.title).lineLimit(2).foregroundStyle(.primary)
                            Text("\(dl.count(for: m)) chapters").font(.caption).foregroundStyle(.secondary)
                        }
                        Spacer()
                        Image(systemName: "chevron.right").font(.footnote.weight(.semibold)).foregroundStyle(.tertiary)
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .swipeActions { Button("Delete", role: .destructive) { dl.removeAll(m) }.tint(.red) }
            }
        }
        .navigationTitle("Downloads")
        .navigationDestination(item: $open) { DetailView(manga: $0) }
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
                    .swipeActions { Button("Delete", role: .destructive) { store.uninstall(s) }.tint(.red) }
                }
            }
            Section {
                ForEach(store.repos, id: \.self) { r in
                    NavigationLink { RepoView(url: r) } label: {
                        Text(r).font(.footnote).lineLimit(1)
                    }
                    .swipeActions { Button("Delete", role: .destructive) { store.removeRepo(r) }.tint(.red) }
                }
                Button("Add repository") { adding = true }
            } header: { Text("Repositories") } footer: {
                Text("To use Mihon / keiyoushi extensions, run Suwayomi-Server and add its address here (for example http://192.168.1.5:4567). Install the extensions in Suwayomi, then add their sources from the server entry.")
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

struct AvatarView: View {
    let profile: Profile
    let size: CGFloat
    var body: some View {
        ZStack {
            Circle().fill(.white)
            Text(profile.initial).font(.system(size: size * 0.42, weight: .bold)).foregroundStyle(.black)
            if let b = profile.avatar, let d = Data(base64Encoded: b), let i = UIImage(data: d) {
                Image(uiImage: i).resizable().scaledToFill()
            } else if let u = URL(string: profile.photo), !profile.photo.isEmpty {
                AsyncImage(url: u) { i in i.image?.resizable().scaledToFill() }
            }
        }
        .frame(width: size, height: size).clipShape(Circle())
    }
}

struct ProfileEditView: View {
    @Environment(Auth.self) var auth
    @Environment(Store.self) var store
    @Environment(\.dismiss) var dismiss
    @State private var nick = ""
    @State private var avatar: String?
    @State private var item: PhotosPickerItem?

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    HStack {
                        Spacer()
                        VStack(spacing: 10) {
                            if let p = auth.profile {
                                AvatarView(profile: Profile(uid: p.uid, email: p.email, name: p.name, photo: avatar == nil ? p.photo : "",
                                                            nick: nick, avatar: avatar), size: 96)
                            }
                            PhotosPicker(selection: $item, matching: .images) { Text("Change photo") }
                            if avatar != nil { Button("Remove photo", role: .destructive) { avatar = nil } }
                        }
                        Spacer()
                    }
                }
                Section("Nickname") {
                    TextField(auth.profile?.name.isEmpty == false ? auth.profile!.name : "Nickname", text: $nick)
                }
            }
            .navigationTitle("Profile")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") { auth.updateProfile(nick: nick, avatar: avatar, store: store); dismiss() }
                }
            }
            .onAppear { nick = auth.profile?.nick ?? ""; avatar = auth.profile?.avatar }
            .onChange(of: item) { _, it in
                Task {
                    guard let d = try? await it?.loadTransferable(type: Data.self), let img = UIImage(data: d) else { return }
                    let side: CGFloat = 256
                    let r = UIGraphicsImageRenderer(size: CGSize(width: side, height: side))
                    let out = r.image { _ in
                        let sc = max(side / img.size.width, side / img.size.height)
                        let w = img.size.width * sc, h = img.size.height * sc
                        img.draw(in: CGRect(x: (side - w) / 2, y: (side - h) / 2, width: w, height: h))
                    }
                    avatar = out.jpegData(compressionQuality: 0.7)?.base64EncodedString()
                }
            }
        }
    }
}
