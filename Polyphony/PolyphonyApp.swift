import SwiftUI

@main
struct PolyphonyApp: App {
    @StateObject private var accountStore = AccountStore()
    @StateObject private var ui = AccountUICoordinator()
    @StateObject private var enterNewlineSetting = EnterNewlineSetting()

    var body: some Scene {
        Window("Polyphony", id: "main") {
            ContentView(
                store: accountStore,
                ui: ui,
                enterNewlineSetting: enterNewlineSetting
            )
        }
        .defaultSize(width: 1100, height: 760)
        .commands {
            CommandGroup(replacing: .newItem) {}
            AccountCommands(
                store: accountStore,
                ui: ui,
                enterNewline: enterNewlineSetting
            )
        }
    }
}
