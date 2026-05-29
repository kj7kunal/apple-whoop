import SwiftUI

@main
struct ValidationCompanionWatchApp: App {
    @StateObject private var workoutManager = CalibrationWorkoutManager()

    var body: some Scene {
        WindowGroup {
            WatchContentView()
                .environmentObject(workoutManager)
        }
    }
}
