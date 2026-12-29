import SwiftUI

@main
struct SkiAirApp: App {
    @StateObject private var coordinator = SkiRecordingCoordinator()

    var body: some Scene {
        WindowGroup {
            MainTabView(coordinator: coordinator)
        }
    }
}
