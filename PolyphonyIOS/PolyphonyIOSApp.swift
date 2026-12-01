import SwiftUI

@main
struct PolyphonyIOSApp: App {
    @StateObject private var accountStore = AccountStore()
    @StateObject private var browserTabs = BrowserTabStore()
    @StateObject private var tabSelection = TabSelectionStore()
    @StateObject private var ui = AccountUICoordinator()
    @StateObject private var enterNewlineSetting = EnterNewlineSetting()

    var body: some Scene {
        WindowGroup {
            IOSContentView(
                store: accountStore,
                browserTabs: browserTabs,
                tabSelection: tabSelection,
                ui: ui,
                enterNewlineSetting: enterNewlineSetting
            )
        }
    }
}
