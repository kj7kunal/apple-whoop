import Foundation
import HealthKit
import WatchKit

@MainActor
final class CalibrationWorkoutManager: NSObject, ObservableObject {
    @Published private(set) var isActive = false
    @Published private(set) var activeContext: CalibrationContext?
    @Published private(set) var latestHeartRate: Double?
    @Published private(set) var elapsedText = "00:00"

    private let healthStore = HKHealthStore()
    private let reporter = WatchEventReporter()
    private var session: HKWorkoutSession?
    private var builder: HKLiveWorkoutBuilder?
    private var activeBlockID: UUID?
    private var startedAt: Date?
    private var timer: Timer?

    func start(context: CalibrationContext) {
        guard !isActive else { return }
        Task {
            do {
                try await requestAuthorizationIfNeeded()
                try startWorkout(context: context)
            } catch {
                reporter.send(eventType: "failed", blockID: activeBlockID, details: error.localizedDescription)
            }
        }
    }

    func stop(reason: String) {
        let stoppedAt = Date()
        let blockID = activeBlockID
        let contextValue = activeContext?.rawValue ?? ""
        let workoutSession = session
        let workoutBuilder = builder
        let reporter = reporter

        timer?.invalidate()
        timer = nil
        workoutSession?.end()

        if let workoutBuilder {
            workoutBuilder.endCollection(withEnd: stoppedAt) { _, collectionError in
                if let collectionError {
                    reporter.send(eventType: "failed", blockID: blockID, details: collectionError.localizedDescription, timestamp: stoppedAt)
                    return
                }
                workoutBuilder.finishWorkout { workout, finishError in
                    if let finishError {
                        reporter.send(eventType: "failed", blockID: blockID, details: finishError.localizedDescription, workoutUUID: workout?.uuid, timestamp: stoppedAt)
                    } else {
                        reporter.send(eventType: reason, blockID: blockID, details: contextValue, workoutUUID: workout?.uuid, timestamp: stoppedAt)
                    }
                }
            }
        } else {
            reporter.send(eventType: reason, blockID: blockID, details: contextValue, timestamp: stoppedAt)
        }

        isActive = false
        activeContext = nil
        latestHeartRate = nil
        elapsedText = "00:00"
        session = nil
        builder = nil
        activeBlockID = nil
        startedAt = nil
    }

    private func requestAuthorizationIfNeeded() async throws {
        guard HKHealthStore.isHealthDataAvailable() else { return }
        let heartRate = HKObjectType.quantityType(forIdentifier: .heartRate)!
        try await healthStore.requestAuthorization(
            toShare: Set<HKSampleType>([HKObjectType.workoutType()]),
            read: Set<HKObjectType>([heartRate])
        )
    }

    private func startWorkout(context: CalibrationContext) throws {
        let blockID = UUID()
        activeBlockID = blockID
        activeContext = context
        startedAt = Date()

        let configuration = HKWorkoutConfiguration()
        configuration.activityType = .other
        configuration.locationType = .unknown

        let session = try HKWorkoutSession(healthStore: healthStore, configuration: configuration)
        let builder = session.associatedWorkoutBuilder()
        builder.dataSource = HKLiveWorkoutDataSource(healthStore: healthStore, workoutConfiguration: configuration)
        session.delegate = self
        builder.delegate = self

        self.session = session
        self.builder = builder

        let metadata: [String: Any] = [
            "calibration_block_id": blockID.uuidString,
            "calibration_context": context.rawValue,
            "study_app": "apple-whoop-validation-companion"
        ]
        builder.addMetadata(metadata) { _, _ in }

        let now = Date()
        session.startActivity(with: now)
        builder.beginCollection(withStart: now) { _, _ in }

        isActive = true
        reporter.send(eventType: "started", blockID: blockID, details: context.rawValue)
        startTimer(durationMinutes: context.defaultMinutes)
    }

    private func startTimer(durationMinutes: Int) {
        timer?.invalidate()
        timer = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] _ in
            Task { @MainActor in
                self?.tick(durationMinutes: durationMinutes)
            }
        }
    }

    private func tick(durationMinutes: Int) {
        guard let startedAt else { return }
        let elapsed = Date().timeIntervalSince(startedAt)
        let minutes = Int(elapsed) / 60
        let seconds = Int(elapsed) % 60
        elapsedText = String(format: "%02d:%02d", minutes, seconds)
        if elapsed >= TimeInterval(durationMinutes * 60) {
            WKInterfaceDevice.current().play(.notification)
            stop(reason: "auto_stopped")
        }
    }
}

extension CalibrationWorkoutManager: HKWorkoutSessionDelegate {
    nonisolated func workoutSession(_ workoutSession: HKWorkoutSession, didChangeTo toState: HKWorkoutSessionState, from fromState: HKWorkoutSessionState, date: Date) {}

    nonisolated func workoutSession(_ workoutSession: HKWorkoutSession, didFailWithError error: Error) {
        Task { @MainActor in
            self.stop(reason: "failed")
        }
    }
}

extension CalibrationWorkoutManager: HKLiveWorkoutBuilderDelegate {
    nonisolated func workoutBuilderDidCollectEvent(_ workoutBuilder: HKLiveWorkoutBuilder) {}

    nonisolated func workoutBuilder(_ workoutBuilder: HKLiveWorkoutBuilder, didCollectDataOf collectedTypes: Set<HKSampleType>) {
        guard collectedTypes.contains(HKObjectType.quantityType(forIdentifier: .heartRate)!) else { return }
        let heartRateType = HKObjectType.quantityType(forIdentifier: .heartRate)!
        let value = workoutBuilder.statistics(for: heartRateType)?
            .mostRecentQuantity()?
            .doubleValue(for: HKUnit.count().unitDivided(by: .minute()))
        Task { @MainActor in
            self.latestHeartRate = value
        }
    }
}
