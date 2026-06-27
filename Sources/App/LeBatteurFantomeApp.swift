import SwiftUI

@main
struct LeBatteurFantomeApp: App {
    var body: some Scene {
        WindowGroup {
            ContentView()
        }
        .windowStyle(.hiddenTitleBar)
        .windowResizability(.contentMinSize)
        .commands {
            // Replace the default New/Save menu noise with nothing relevant; keep
            // the app focused. The About panel carries the credit.
            CommandGroup(replacing: .newItem) { }
        }
    }
}
