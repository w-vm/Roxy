import SwiftUI

@main
struct RoxyApp: App {
    @State private var store = Store()
    @State private var auth = Auth()
    @State private var dl = Downloads()
    @AppStorage("appearance") private var appearance = "dark"

    var body: some Scene {
        WindowGroup {
            TabView(selection: $store.tab) {
                Tab("Home", image: "tab-hat", value: 0) { HomeView() }
                Tab("Library", image: "tab-panty", value: 1) { LibraryView() }
                Tab("Settings", image: "tab-staff", value: 2) { SettingsView() }
            }
            .tint(.primary)
            .environment(store)
            .environment(auth)
            .environment(dl)
            .overlay(alignment: .top) { DownloadBanner().environment(dl) }
            .preferredColorScheme(appearance == "light" ? .light : .dark)
            .task { await auth.restore(store) }
            .task {
                // warm up the built-in engine when a local extension source is installed
                if store.installed.contains(where: { $0.baseUrl == LocalEngine.base }) { _ = await LocalEngine.shared.ensureUp() }
            }
            .onChange(of: store.version) { _, _ in auth.scheduleSync(store) }
        }
    }
}
