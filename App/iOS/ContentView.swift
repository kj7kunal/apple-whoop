import HealthKit
import SwiftUI

struct ContentView: View {
    @EnvironmentObject private var store: StudyStore
    @EnvironmentObject private var healthKit: HealthKitStudyExporter
    @EnvironmentObject private var notifications: StudyNotificationScheduler

    var body: some View {
        Group {
            if store.isLoaded {
                TabView {
                    NavigationStack {
                        TodayView()
                    }
                    .tabItem { Label("Today", systemImage: "sun.max") }

                    NavigationStack {
                        LabelEntryView()
                    }
                    .tabItem { Label("Labels", systemImage: "checklist") }

                    NavigationStack {
                        ExportView()
                    }
                    .tabItem { Label("Export", systemImage: "square.and.arrow.up") }

                    NavigationStack {
                        SettingsView()
                    }
                    .tabItem { Label("Settings", systemImage: "gear") }
                }
            } else {
                ProgressView("Loading study state")
            }
        }
    }
}

struct TodayView: View {
    @EnvironmentObject private var store: StudyStore
    @EnvironmentObject private var notifications: StudyNotificationScheduler

    var body: some View {
        List {
            Section("Participant") {
                Text(store.participantID)
                    .font(.footnote.monospaced())
            }

            Section("Study Actions") {
                NavigationLink("Log readiness label") {
                    LabelEntryView()
                }
                Button("Schedule 14-day reminders") {
                    Task { await notifications.scheduleDefaultStudyPrompts() }
                }
            }

            Section("Calibration Blocks") {
                ForEach(CalibrationContext.allCases.filter { $0 != .actualWorkout }) { context in
                    Button("Plan \(context.title)") {
                        store.upsertBlock(store.makeScheduledBlock(context: context))
                    }
                }
                if store.calibrationBlocks.isEmpty {
                    Text("No calibration blocks yet")
                        .foregroundStyle(.secondary)
                } else {
                    ForEach(store.calibrationBlocks.sorted { $0.plannedStart > $1.plannedStart }.prefix(5)) { block in
                        VStack(alignment: .leading) {
                            Text(block.context.title)
                            Text(block.status.rawValue)
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                    }
                }
            }
        }
        .navigationTitle("Validation")
    }
}

struct LabelEntryView: View {
    @EnvironmentObject private var store: StudyStore

    @State private var readiness = 3.0
    @State private var soreness = 2.0
    @State private var sleepQuality = 3.0
    @State private var stress = 2.0
    @State private var illness = false
    @State private var alcohol = false
    @State private var caffeine = false
    @State private var travel = false
    @State private var lateMeal = false
    @State private var wakeTime = Date()
    @State private var notes = ""
    @State private var saved = false

    var body: some View {
        Form {
            Section("Morning Label") {
                Stepper("Readiness: \(Int(readiness))", value: $readiness, in: 1...5, step: 1)
                Stepper("Soreness: \(Int(soreness))", value: $soreness, in: 1...5, step: 1)
                Stepper("Sleep quality: \(Int(sleepQuality))", value: $sleepQuality, in: 1...5, step: 1)
                Stepper("Stress: \(Int(stress))", value: $stress, in: 1...5, step: 1)
                DatePicker("Wake time", selection: $wakeTime, displayedComponents: [.hourAndMinute, .date])
            }

            Section("Context") {
                Toggle("Illness symptoms", isOn: $illness)
                Toggle("Alcohol last night", isOn: $alcohol)
                Toggle("Caffeine unusually high", isOn: $caffeine)
                Toggle("Travel / timezone disruption", isOn: $travel)
                Toggle("Late heavy meal", isOn: $lateMeal)
            }

            Section("Notes") {
                TextField("Optional notes", text: $notes, axis: .vertical)
            }

            Button(saved ? "Saved" : "Save label") {
                let now = Date()
                let label = ReadinessLabel(
                    participantID: store.participantID,
                    date: Self.wakeDateString(wakeTime),
                    readiness1To5: Int(readiness),
                    soreness1To5: Int(soreness),
                    sleepQuality1To5: Int(sleepQuality),
                    stress1To5: Int(stress),
                    illnessFlag: illness,
                    alcoholFlag: alcohol,
                    caffeineFlag: caffeine,
                    travelFlag: travel,
                    lateMealFlag: lateMeal,
                    notes: notes,
                    labelTimestamp: now,
                    wakeTime: wakeTime,
                    timezoneID: TimeZone.current.identifier,
                    createdAt: now,
                    updatedAt: now
                )
                store.saveLabel(label)
                saved = true
            }
        }
        .navigationTitle("Readiness Label")
    }

    private static func wakeDateString(_ date: Date) -> String {
        let formatter = DateFormatter()
        formatter.calendar = Calendar.current
        formatter.timeZone = TimeZone.current
        formatter.dateFormat = "yyyy-MM-dd"
        return formatter.string(from: date)
    }
}

struct ExportView: View {
    @EnvironmentObject private var store: StudyStore
    @EnvironmentObject private var healthKit: HealthKitStudyExporter

    var body: some View {
        List {
            Section("HealthKit") {
                Button("Request HealthKit permission") {
                    Task { await healthKit.requestAuthorization() }
                }
                Text(healthKit.statusMessage)
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }

            Section("Bundle") {
                Button("Export study bundle") {
                    Task { await healthKit.exportBundle(store: store) }
                }
                .disabled(healthKit.isExporting)
                Label {
                    Text("Exports contain raw HealthKit samples, notes, source/device metadata, and timezone. Share only with trusted destinations.")
                } icon: {
                    Image(systemName: "exclamationmark.triangle")
                }
                .font(.footnote)
                .foregroundStyle(.secondary)
                if let url = healthKit.lastExportURL {
                    ShareLink(item: url) {
                        Label("Share export folder", systemImage: "square.and.arrow.up")
                    }
                    Text(url.path)
                        .font(.caption2.monospaced())
                        .foregroundStyle(.secondary)
                    Button("Delete last export", role: .destructive) {
                        healthKit.deleteLastExport()
                    }
                }
            }
        }
        .navigationTitle("Export")
    }
}

struct SettingsView: View {
    @EnvironmentObject private var store: StudyStore
    @EnvironmentObject private var notifications: StudyNotificationScheduler
    @EnvironmentObject private var watchReceiver: WatchMessageReceiver
    @State private var showingEraseConfirmation = false

    var body: some View {
        List {
            Section("Notifications") {
                Button("Request notification permission") {
                    Task { await notifications.requestAuthorization() }
                }
                Text(String(describing: notifications.authorizationStatus))
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }

            Section("Watch Sync") {
                Text(watchReceiver.lastMessage)
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }

            Section("Local Study Data") {
                Button("Erase local study data", role: .destructive) {
                    showingEraseConfirmation = true
                }
                Text("Removes local labels, calibration blocks, watch events, and participant ID from this device.")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
        }
        .navigationTitle("Settings")
        .confirmationDialog("Erase local study data?", isPresented: $showingEraseConfirmation, titleVisibility: .visible) {
            Button("Erase local study data", role: .destructive) {
                store.eraseStudyData()
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("This cannot be undone. Export first if you need to keep the study bundle.")
        }
        .task {
            await notifications.refreshAuthorizationStatus()
        }
    }
}
