// Menu bar app entry point for sleepless.

import SwiftUI

@main
struct SleeplessApp: App {
    // The one shared model. Lives as long as the app.
    @StateObject private var model = ReportModel()

    var body: some Scene {
        MenuBarExtra("sleepless", systemImage: "bolt.badge.clock") {
            ReportView()
                .environmentObject(model)
        }
        .menuBarExtraStyle(.window)
    }
}
