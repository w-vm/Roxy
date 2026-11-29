import SwiftUI

struct SettingsView: View {
    var body: some View {
        NavigationStack {
            Form {
                Section("Content") {
                    NavigationLink("Sources") { SourcesView() }
                }
                Section("About") {
                    HStack(spacing: 8) {
                        Text("Made by").foregroundStyle(.secondary)
                        Text("wvm").underline()
                        AsyncImage(url: URL(string: "https://github.com/w-vm.png")) { p in
                            if let i = p.image { i.resizable().scaledToFill() } else { Color.gray.opacity(0.3) }
                        }
                        .frame(width: 24, height: 24).clipShape(Circle())
                    }
                    LabeledContent("Version", value: "1.0 (native)")
                }
            }
            .navigationTitle("Settings")
        }
    }
}

struct SourcesView: View {
    @Environment(Store.self) var store
    @State private var adding = false
    @State private var url = ""

    var body: some View {
        List {
            Section("Installed") {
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
            Button("Add") { store.addRepo(url.trimmingCharacters(in: .whitespaces)); url = "" }
            Button("Cancel", role: .cancel) {}
        }
    }
}

struct RepoView: View {
    @Environment(Store.self) var store
    let url: String
    @State private var index: RepoIndex?
    @State private var err: String?

    var body: some View {
        List {
            if let err { Text(err).foregroundStyle(.secondary) }
            ForEach((index?.sources ?? []).filter { $0.nsfw != true }) { s in
                HStack {
                    VStack(alignment: .leading) {
                        Text(s.name)
                        Text("\(s.lang) · \(s.type)").font(.caption).foregroundStyle(.secondary)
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
        .navigationTitle(index?.name ?? "Repository")
        .task {
            do { index = try await store.fetchRepo(url) } catch { err = "Couldn't load this repository." }
        }
    }
}
