import SwiftUI

@main
struct PaneloApp: App {
    @StateObject private var store = ProjectStore()

    var body: some Scene {
        WindowGroup {
            ProjectsView()
                .environmentObject(store)
        }
    }
}
