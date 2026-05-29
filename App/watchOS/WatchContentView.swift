import SwiftUI

struct WatchContentView: View {
    @EnvironmentObject private var workoutManager: CalibrationWorkoutManager

    var body: some View {
        NavigationStack {
            List {
                if workoutManager.isActive {
                    Section("Active Block") {
                        Text(workoutManager.activeContext?.title ?? "Calibration")
                            .font(.headline)
                        Text(workoutManager.elapsedText)
                            .font(.title2.monospacedDigit())
                        if let heartRate = workoutManager.latestHeartRate {
                            Text("\(Int(heartRate)) bpm")
                        } else {
                            Text("Waiting for HR")
                                .foregroundStyle(.secondary)
                        }
                        Button(role: .destructive) {
                            workoutManager.stop(reason: "manual_stop")
                        } label: {
                            Label("Stop", systemImage: "stop.fill")
                        }
                    }
                } else if workoutManager.isStarting {
                    Section("Starting") {
                        ProgressView()
                        Text("Starting workout")
                            .foregroundStyle(.secondary)
                    }
                } else if workoutManager.isStopping {
                    Section("Stopping") {
                        ProgressView()
                        Text("Saving workout")
                            .foregroundStyle(.secondary)
                    }
                } else {
                    Section("Start Calibration") {
                        ForEach(CalibrationContext.allCases.filter { $0 != .actualWorkout }) { context in
                            Button {
                                workoutManager.start(context: context)
                            } label: {
                                VStack(alignment: .leading) {
                                    Text(context.title)
                                    Text("\(context.defaultMinutes) min")
                                        .font(.caption2)
                                        .foregroundStyle(.secondary)
                                }
                            }
                            .disabled(!workoutManager.canStart)
                        }
                    }
                }

            }
            .navigationTitle("Validation")
        }
    }
}
