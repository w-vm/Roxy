import SwiftUI

@main
struct RoxyApp: App {
    @State private var store = Store()
    var body: some Scene {
        WindowGroup {
            TabView {
                Tab("Home", image: "tab-hat") { HomeView() }
                Tab("Library", image: "tab-panty") { LibraryView() }
                Tab("Settings", image: "tab-staff") { SettingsView() }
            }
            .environment(store)
        }
    }
}
