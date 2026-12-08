import SwiftUI
import Observation

let keiyoushiIndex = "https://raw.githubusercontent.com/keiyoushi/extensions/repo/index.pb"

struct ExtStore: Identifiable, Hashable { var id: String; var name: String }

struct ExtItem: Identifiable, Hashable {
    var id: String            // package name
    var name: String
    var lang: String
    var version: String
    var warning: String       // SAFE / MIXED / NSFW
    var icon: String
    var installed: Bool
    var hasUpdate: Bool
}

struct SrcInfo { var id: String; var name: String; var lang: String; var warning: String; var icon: String }

/// Roxy only offers these language groups (the rest of the ~1700 extensions are hidden).
let langOrder = ["all", "ar", "en", "ja", "ko", "zh"]
let langChoices: [(String, String)] = [("", "All languages"), ("ar", "Arabic"), ("en", "English"),
                                       ("ja", "Japanese"), ("ko", "Korean"), ("zh", "Chinese")]
func langGroup(_ code: String) -> String? {
    let c = code.lowercased()
    if c == "all" { return "all" }
    for g in ["ar", "en", "ja", "ko", "zh"] where c == g || c.hasPrefix(g + "-") { return g }
    return nil
}
func langLabel(_ code: String) -> String {
    switch code {
    case "all": return "Multi"
    case "ar": return "Arabic"
    case "en": return "English"
    case "ja": return "Japanese"
    case "ko": return "Korean"
    case "zh": return "Chinese"
    default: return code
    }
}

/// github.com/<o>/<r>/raw/<ref>/<path>  ->  raw.githubusercontent.com/<o>/<r>/<ref>/<path>
func normalizeRepoURL(_ s: String) -> String {
    let t = s.trimmingCharacters(in: .whitespacesAndNewlines)
    guard let r = t.range(of: #"^https://github\.com/([^/]+)/([^/]+)/raw/(.+)$"#, options: .regularExpression) else { return t }
    let rest = String(t[r]).replacingOccurrences(of: "https://github.com/", with: "")
    let parts = rest.components(separatedBy: "/")
    guard parts.count > 3 else { return t }
    return "https://raw.githubusercontent.com/" + parts[0] + "/" + parts[1] + "/" + parts[3...].joined(separator: "/")
}

enum Gql {
    static func run(_ q: String, timeout: TimeInterval = 900) async -> [String: Any]? {
        guard await LocalEngine.shared.ensureUp() else { return nil }
        let s = await Engine.gql(q, timeout: timeout)
        guard let d = s.data(using: .utf8),
              let j = try? JSONSerialization.jsonObject(with: d) as? [String: Any] else { return nil }
        return j
    }
    static func error(_ j: [String: Any]?) -> String? {
        guard let j else { return "The engine is not responding." }
        if let e = (j["errors"] as? [[String: Any]])?.first { return (e["message"] as? String) ?? "Unknown error" }
        return nil
    }
    static func nodes(_ j: [String: Any]?, _ key: String) -> [[String: Any]] {
        (((j?["data"] as? [String: Any])?[key] as? [String: Any])?["nodes"] as? [[String: Any]]) ?? []
    }
}

@MainActor @Observable final class ExtModel {
    var stores: [ExtStore] = []
    var items: [ExtItem] = []
    var busy: Set<String> = []
    var loading = false
    var error: String?

    func loadStores() async {
        loading = true; defer { loading = false }
        let j = await Gql.run("{ extensionStores { nodes { name indexUrl } } }")
        if let e = Gql.error(j) { error = e; return }
        stores = Gql.nodes(j, "extensionStores").compactMap { n in
            guard let u = n["indexUrl"] as? String else { return nil }
            return ExtStore(id: u, name: (n["name"] as? String) ?? u)
        }
    }
    func addStore(_ raw: String) async -> String? {
        let u = normalizeRepoURL(raw).replacingOccurrences(of: "\"", with: "")
        guard !u.isEmpty else { return nil }
        let j = await Gql.run("mutation { addExtensionStore(input:{indexUrl:\"\(u)\"}) { extensionStore { name indexUrl } } }")
        if let e = Gql.error(j) { return e }
        await loadStores()
        return nil
    }
    func removeStore(_ url: String) async {
        _ = await Gql.run("mutation { removeExtensionStore(input:{indexUrl:\"\(url)\"}) { extensionStore { indexUrl } } }")
        await loadStores()
    }

    private func query(_ store: String) async -> [ExtItem]? {
        let q = "{ extensions(condition:{storeIndexUrl:\"\(store)\"}) { nodes { pkgName name lang versionName contentWarning iconUrl isInstalled hasUpdate isObsolete } } }"
        let j = await Gql.run(q)
        if let e = Gql.error(j) { error = e; return nil }
        return Gql.nodes(j, "extensions").compactMap { n in
            guard let pkg = n["pkgName"] as? String, (n["isObsolete"] as? Bool) != true,
                  let g = langGroup(n["lang"] as? String ?? "all") else { return nil }
            return ExtItem(id: pkg, name: (n["name"] as? String ?? pkg).replacingOccurrences(of: "Tachiyomi: ", with: ""),
                           lang: g, version: n["versionName"] as? String ?? "",
                           warning: n["contentWarning"] as? String ?? "SAFE", icon: n["iconUrl"] as? String ?? "",
                           installed: n["isInstalled"] as? Bool ?? false, hasUpdate: n["hasUpdate"] as? Bool ?? false)
        }.sorted { $0.name.lowercased() < $1.name.lowercased() }
    }
    func loadExtensions(_ store: String, fetch: Bool) async {
        loading = true; defer { loading = false }
        var list = fetch ? [] : (await query(store) ?? [])
        if list.isEmpty {
            let j = await Gql.run("mutation { fetchExtensions(input:{}) { extensions { pkgName } } }")
            if let e = Gql.error(j) { error = e; return }
            list = await query(store) ?? []
        }
        items = list
        let last = UserDefaults.standard.object(forKey: "extIndexRefreshed") as? Date ?? .distantPast
        if !fetch, Date().timeIntervalSince(last) > 1800, !list.isEmpty {
            if await refreshIndex() { items = await query(store) ?? items }
        }
    }

    /// The engine keeps its own copy of the repository index; Keiyoushi deletes old release files, so the copy goes stale.
    func refreshIndex() async -> Bool {
        let j = await Gql.run("mutation { fetchExtensions(input:{}) { extensions { pkgName } } }")
        if Gql.error(j) == nil { UserDefaults.standard.set(Date(), forKey: "extIndexRefreshed"); return true }
        return false
    }
    private func friendly(_ e: String) -> String {
        e.contains("404") ? "The extension file is no longer available online (HTTP 404). Pull down to refresh the list, then try again." : e
    }

    func sources() async -> [SrcInfo] {
        let j = await Gql.run("{ sources { nodes { id name displayName lang contentWarning iconUrl } } }")
        return Gql.nodes(j, "sources").compactMap { n in
            guard let id = n["id"] as? String else { return nil }
            return SrcInfo(id: id, name: (n["name"] as? String) ?? (n["displayName"] as? String) ?? id,
                           lang: n["lang"] as? String ?? "", warning: n["contentWarning"] as? String ?? "SAFE",
                           icon: n["iconUrl"] as? String ?? "")
        }
    }
    private func setInstalled(_ pkg: String, _ on: Bool, update: Bool = false) {
        if let i = items.firstIndex(where: { $0.id == pkg }) { items[i].installed = on; if on { items[i].hasUpdate = false } }
    }
    func install(_ it: ExtItem, into store: Store, update: Bool = false) async {
        busy.insert(it.id); defer { busy.remove(it.id) }
        let before = Set((await sources()).map(\.id))
        let patch = update ? "update:true" : "install:true"
        let mutation = "mutation { updateExtension(input:{id:\"\(it.id)\", patch:{\(patch)}}) { extension { pkgName isInstalled } } }"
        var j = await Gql.run(mutation)
        if let e = Gql.error(j), e.contains("404") {          // stale index: refresh it and retry once
            _ = await refreshIndex()
            j = await Gql.run(mutation)
        }
        if let e = Gql.error(j) { error = friendly(e); return }
        let found = await sources().filter { ($0.icon.hasSuffix(it.id) || !before.contains($0.id)) && langGroup($0.lang) != nil }
        // an extension with an "all languages" source: install only that one, under the plain extension name
        let mine = found.contains { $0.lang == "all" } ? found.filter { $0.lang == "all" } : found
        for s in mine {
            store.install(SourceDef(id: "\(s.id)@\(LocalEngine.base)", name: sourceLabel(it.name, s.lang, multi: mine.count > 1),
                                    lang: s.lang, type: "suwayomi", baseUrl: LocalEngine.base, nsfw: s.warning == "NSFW"))
        }
        setInstalled(it.id, true)
    }
    func uninstall(_ it: ExtItem, from store: Store) async {
        busy.insert(it.id); defer { busy.remove(it.id) }
        let sids = Set((await sources()).filter { $0.icon.hasSuffix(it.id) }.map(\.id))
        let j = await Gql.run("mutation { updateExtension(input:{id:\"\(it.id)\", patch:{uninstall:true}}) { extension { pkgName } } }")
        if let e = Gql.error(j) { error = e; return }
        for d in store.installed where sids.contains(String(d.id.split(separator: "@").first ?? "")) { store.uninstall(d) }
        setInstalled(it.id, false)
    }
}

struct ExtReposView: View {
    @State private var model = ExtModel()
    @State private var adding = false
    @State private var url = ""
    @State private var msg: String?
    private var engine: LocalEngine { LocalEngine.shared }

    var body: some View {
        List {
            if engine.state == .starting || (model.loading && model.stores.isEmpty) {
                HStack(spacing: 12) { ProgressView(); Text("Starting the engine… the first start takes about 20 seconds.").font(.footnote).foregroundStyle(.secondary) }
            }
            if case .failed(let why) = engine.state { Text("Engine error: \(why)").font(.footnote).foregroundStyle(.red) }
            ForEach(model.stores) { s in
                NavigationLink { ExtListView(storeUrl: s.id, title: s.name) } label: {
                    HStack(spacing: 14) {
                        Image(systemName: "puzzlepiece.extension.fill").font(.title2).foregroundStyle(.secondary).frame(width: 36)
                        VStack(alignment: .leading, spacing: 3) {
                            Text(s.name).font(.headline)
                            Text(s.id).font(.footnote).foregroundStyle(.secondary).lineLimit(2)
                        }
                    }
                }
                .swipeActions(edge: .trailing, allowsFullSwipe: false) {
                    Button { Task { await model.removeStore(s.id) } } label: { Label("Delete", systemImage: "trash") }.tint(.red)
                }
            }
            Section {
                Button { adding = true } label: { Label("Add repository", systemImage: "plus.circle.fill") }
                if !model.stores.contains(where: { $0.id.contains("keiyoushi") }) {
                    Button { Task { msg = await model.addStore(keiyoushiIndex) } } label: { Label("Add Keiyoushi", systemImage: "sparkles") }
                }
            } footer: { Text("Paste a repository link such as https://github.com/keiyoushi/extensions/raw/repo/index.pb") }
        }
        .navigationTitle("Extension repositories")
        .task { await model.loadStores() }
        .alert("Add repository", isPresented: $adding) {
            TextField("https://…/index.pb", text: $url).textInputAutocapitalization(.never).autocorrectionDisabled()
            Button("Add") { let u = url; url = ""; Task { msg = await model.addStore(u) } }
            Button("Cancel", role: .cancel) { url = "" }
        }
        .alert("Couldn't add repository", isPresented: Binding(get: { msg != nil }, set: { if !$0 { msg = nil } })) {
            Button("OK", role: .cancel) {}
        } message: { Text(msg ?? "") }
    }
}

struct ExtListView: View {
    @Environment(Store.self) var store
    let storeUrl: String
    let title: String
    @State private var model = ExtModel()
    @State private var q = ""
    @State private var lang = ""
    @State private var onlyInstalled = false

    private var shown: [ExtItem] {
        let t = q.trimmingCharacters(in: .whitespaces).lowercased()
        return model.items.filter { (!onlyInstalled || $0.installed) && (lang.isEmpty || $0.lang == lang) && (t.isEmpty || $0.name.lowercased().contains(t)) }
    }
    private var groups: [(String, [ExtItem])] {
        let d = Dictionary(grouping: shown, by: \.lang)
        return langOrder.compactMap { k in d[k].map { (k, $0) } }
    }
    private func subtitle(_ it: ExtItem) -> String {
        var p = [langLabel(it.lang), it.version]
        if it.warning == "NSFW" { p.append("18+") } else if it.warning == "MIXED" { p.append("Mixed") }
        return p.filter { !$0.isEmpty }.joined(separator: " ")
    }

    private var installedCount: Int { model.items.filter(\.installed).count }

    var body: some View {
        List {
            Section {
                Picker("Show", selection: $onlyInstalled) {
                    Text("All").tag(false)
                    Text("Installed (\(installedCount))").tag(true)
                }
                .pickerStyle(.segmented)
                .listRowBackground(Color.clear)
            }
            ForEach(groups, id: \.0) { g in
                Section(langLabel(g.0)) {
                    ForEach(g.1) { it in
                        HStack(spacing: 14) {
                            ExtIcon(pkg: it.id, path: it.icon, cdn: storeUrl.contains("keiyoushi"))
                            VStack(alignment: .leading, spacing: 3) {
                                Text(it.name).font(.headline).lineLimit(1)
                                Text(subtitle(it)).font(.subheadline).foregroundStyle(.secondary)
                            }
                            Spacer()
                            trailing(it)
                        }
                        .swipeActions(edge: .trailing, allowsFullSwipe: false) {
                            if it.installed {
                                Button { Task { await model.uninstall(it, from: store) } } label: { Label("Delete", systemImage: "trash") }
                                    .tint(.red)
                            }
                        }
                    }
                }
            }
        }
        .overlay {
            if model.loading && model.items.isEmpty {
                VStack(spacing: 10) { ProgressView(); Text("Loading extensions…").font(.footnote).foregroundStyle(.secondary) }
            }
        }
        .searchable(text: $q, prompt: "Search extensions")
        .navigationTitle(title)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Menu {
                    Picker("Language", selection: $lang) {
                        ForEach(langChoices, id: \.0) { Text($0.1).tag($0.0) }
                    }
                } label: { Image(systemName: "character.bubble") }
            }
        }
        .refreshable { await model.loadExtensions(storeUrl, fetch: true) }
        .task { await model.loadExtensions(storeUrl, fetch: false) }
        .alert("Something went wrong", isPresented: Binding(get: { model.error != nil }, set: { if !$0 { model.error = nil } })) {
            Button("OK", role: .cancel) {}
        } message: { Text(model.error ?? "") }
    }

    @ViewBuilder private func trailing(_ it: ExtItem) -> some View {
        if model.busy.contains(it.id) {
            ProgressView()
        } else if it.installed && it.hasUpdate {
            Button("Update") { Task { await model.install(it, into: store, update: true) } }.buttonStyle(.glass)
        } else if it.installed {
            Image(systemName: "checkmark.circle.fill").foregroundStyle(.secondary).font(.title3)
        } else {
            Button("Add") { Task { await model.install(it, into: store) } }.buttonStyle(.glass)
        }
    }
}


/// Extension icon. Keiyoushi icons come straight from their CDN, so scrolling never loads the built-in engine.
struct ExtIcon: View {
    let pkg: String
    let path: String
    let cdn: Bool
    @State private var ready = false
    private var url: String {
        let prefix = "eu.kanade.tachiyomi.extension."
        if cdn, pkg.hasPrefix(prefix) {
            let parts = pkg.dropFirst(prefix.count).split(separator: ".")
            if parts.count >= 2 {
                return "https://cdn.jsdelivr.net/gh/keiyoushi/extensions-source@main/src/\(parts[0])/\(parts[1])/res/mipmap-xhdpi/ic_launcher.png"
            }
        }
        return path.isEmpty ? "" : LocalEngine.base + path
    }
    var body: some View {
        Group {
            if ready && !url.isEmpty {
                RemoteImage(url: url, fill: true)
            } else {
                RoundedRectangle(cornerRadius: 11).fill(.quaternary)
            }
        }
        .frame(width: 52, height: 52)
        .clipShape(RoundedRectangle(cornerRadius: 11))
        .task {
            do { try await Task.sleep(nanoseconds: 300_000_000); ready = true } catch {}
        }
    }
}

/// "3asq" for a single source, "3Hentai (AR)" when the extension provides several languages.
func sourceLabel(_ extName: String, _ lang: String, multi: Bool) -> String {
    guard multi else { return extName }
    return extName + " (" + (langGroup(lang) ?? lang).uppercased() + ")"
}

/// Keeps the saved names of built-in sources in sync with the extension names (e.g. "3asq").
@MainActor func syncLocalSources(_ store: Store) async {
    let srcs = await ExtModel().sources()
    let j = await Gql.run("{ extensions { nodes { pkgName name isInstalled } } }")
    let exts: [(pkg: String, name: String)] = Gql.nodes(j, "extensions").compactMap { n in
        guard (n["isInstalled"] as? Bool) == true, let p = n["pkgName"] as? String else { return nil }
        return (p, (n["name"] as? String ?? p).replacingOccurrences(of: "Tachiyomi: ", with: ""))
    }
    let hasAll = Set(exts.filter { e in srcs.contains { $0.icon.hasSuffix(e.pkg) && $0.lang == "all" } }.map(\.pkg))
    var changed = false
    var drop = Set<String>()
    for i in store.installed.indices where store.installed[i].baseUrl == LocalEngine.base {
        let sid = String(store.installed[i].id.split(separator: "@").first ?? "")
        guard let src = srcs.first(where: { $0.id == sid }),
              let ext = exts.first(where: { src.icon.hasSuffix($0.pkg) }) else { continue }
        if hasAll.contains(ext.pkg) && src.lang != "all" { drop.insert(store.installed[i].id); continue }
        let siblings = hasAll.contains(ext.pkg) ? 1 : srcs.filter { $0.icon.hasSuffix(ext.pkg) && langGroup($0.lang) != nil }.count
        let label = sourceLabel(ext.name, src.lang, multi: siblings > 1)
        if store.installed[i].name != label { store.installed[i].name = label; changed = true }
    }
    if !drop.isEmpty { store.installed.removeAll { drop.contains($0.id) }; changed = true }
    if changed { store.save() }
}
