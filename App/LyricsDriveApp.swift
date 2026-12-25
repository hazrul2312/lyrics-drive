import SwiftUI

@main
struct LyricsDriveApp: App {
    @MainActor init() { DeparturePreparation.shared.register() }
    var body: some Scene { WindowGroup { ContentView() } }
}
