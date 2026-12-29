import SwiftUI

@main
struct BandwidthMonitorApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    /// Single shared environment (monitor, settings, persistence), injected into every scene.
    @State private var environment = AppEnvironment.shared

    var body: some Scene {
        Window(Text("Network Monitor", comment: "Main window title"), id: WindowID.main) {
            MainWindowView()
                .appEnvironment(environment)
        }
        .defaultSize(width: 1040, height: 700)
        .windowToolbarStyle(.unified)
        .commands {
            SidebarCommands()
            CommandGroup(replacing: .newItem) {}
        }

        MenuBarExtra {
            MenuBarPopover()
                .appEnvironment(environment)
        } label: {
            MenuBarLabel()
                .appEnvironment(environment)
        }
        .menuBarExtraStyle(.window)
    }
}

enum WindowID {
    static let main = "main"
}
