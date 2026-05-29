import SwiftUI

@main
struct ValidationCompanionApp: App {
    @StateObject private var store = StudyStore()
    @StateObject private var healthKit = HealthKitStudyExporter()
    @StateObject private var notifications = StudyNotificationScheduler()
    @StateObject private var watchReceiver = WatchMessageReceiver()

    var body: some Scene {
        WindowGroup {
            ContentView()
                .environmentObject(store)
                .environmentObject(healthKit)
                .environmentObject(notifications)
                .environmentObject(watchReceiver)
                .task {
                    await store.load()
                    watchReceiver.bind(store: store)
                }
        }
    }
}
