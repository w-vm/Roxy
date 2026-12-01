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
                // start the built-in engine right away so it is ready by the time a source is opened
                try? await Task.sleep(nanoseconds: 1_000_000_000)
                if await LocalEngine.shared.ensureUp() { await syncLocalSources(store) }
            }
            .onChange(of: store.version) { _, _ in auth.scheduleSync(store) }
        }
    }
}
