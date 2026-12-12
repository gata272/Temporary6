import SwiftUI

@main
struct DiscographyCompletionApp: App {
    @StateObject private var store = MusicStore()

    var body: some Scene {
        WindowGroup {
            ContentView()
                .environmentObject(store)
                .tint(Theme.accent)
        }
    }
}
