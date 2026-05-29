import Foundation
import HealthKit
import WatchKit

@MainActor
final class CalibrationWorkoutManager: NSObject, ObservableObject {
    @Published private(set) var isActive = false
    @Published private(set) var isStarting = false
    @Published private(set) var isStopping = false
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

    var canStart: Bool {
        !isActive && !isStarting && !isStopping
    }

    func start(context: CalibrationContext) {
        guard canStart else { return }
        isStarting = true
        latestHeartRate = nil
        elapsedText = "00:00"

        Task {
            do {
                try await requestAuthorizationIfNeeded()
                try await startWorkout(context: context)
            } catch {
                failStart(details: error.localizedDescription)
            }
        }
    }

    func stop(reason: String) {
        stop(reason: reason, details: nil)
    }

    private func stop(reason: String, details: String?) {
        guard isActive || isStarting || session != nil || builder != nil || activeBlockID != nil else { return }
        guard !isStopping else { return }

        isStopping = true
        let stoppedAt = Date()
        let blockID = activeBlockID
        let eventDetails = details ?? activeContext?.rawValue ?? ""
        let workoutSession = session
        let workoutBuilder = builder
        let reporter = reporter

        clearCurrentWorkoutState()
        workoutSession?.end()

        if let workoutBuilder {
            workoutBuilder.endCollection(withEnd: stoppedAt) { _, collectionError in
                if let collectionError {
                    reporter.send(eventType: "failed", blockID: blockID, details: collectionError.localizedDescription, timestamp: stoppedAt)
                    Task { @MainActor in
                        self.isStopping = false
                    }
                    return
                }
                workoutBuilder.finishWorkout { workout, finishError in
                    if let finishError {
                        reporter.send(eventType: "failed", blockID: blockID, details: finishError.localizedDescription, workoutUUID: workout?.uuid, timestamp: stoppedAt)
                    } else {
                        reporter.send(eventType: reason, blockID: blockID, details: eventDetails, workoutUUID: workout?.uuid, timestamp: stoppedAt)
                    }
                    Task { @MainActor in
                        self.isStopping = false
                    }
                }
            }
        } else {
            reporter.send(eventType: reason, blockID: blockID, details: eventDetails, timestamp: stoppedAt)
            isStopping = false
        }
    }

    private func clearCurrentWorkoutState() {
        timer?.invalidate()
        timer = nil
        isActive = false
        isStarting = false
        activeContext = nil
        latestHeartRate = nil
        elapsedText = "00:00"
        session = nil
        builder = nil
        activeBlockID = nil
        startedAt = nil
    }

    private func failStart(details: String) {
        guard !isStopping else { return }

        let failedAt = Date()
        let blockID = activeBlockID
        let workoutSession = session

        clearCurrentWorkoutState()
        workoutSession?.end()
        reporter.send(eventType: "failed", blockID: blockID, details: details, timestamp: failedAt)
    }

    private func requestAuthorizationIfNeeded() async throws {
        guard HKHealthStore.isHealthDataAvailable() else { return }
        let heartRate = HKObjectType.quantityType(forIdentifier: .heartRate)!
        try await healthStore.requestAuthorization(
            toShare: Set<HKSampleType>([HKObjectType.workoutType()]),
            read: Set<HKObjectType>([heartRate])
        )
    }

    private func startWorkout(context: CalibrationContext) async throws {
        let blockID = UUID()
        activeBlockID = blockID
        activeContext = context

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
        try await builder.addMetadata(metadata)

        let now = Date()
        startedAt = now
        session.startActivity(with: now)
        do {
            try await beginCollection(for: builder, start: now)
        } catch {
            guard self.session === session else { return }
            throw error
        }

        guard self.session === session, self.builder === builder, self.activeBlockID == blockID, !isStopping else { return }
        isStarting = false
        isActive = true
        reporter.send(eventType: "started", blockID: blockID, details: context.rawValue)
        startTimer(durationMinutes: context.defaultMinutes)
    }

    private func beginCollection(for builder: HKLiveWorkoutBuilder, start: Date) async throws {
        try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
            builder.beginCollection(withStart: start) { success, error in
                if let error {
                    continuation.resume(throwing: error)
                } else if success {
                    continuation.resume(returning: ())
                } else {
                    continuation.resume(throwing: CalibrationWorkoutError.collectionDidNotStart)
                }
            }
        }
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
            guard self.session === workoutSession else { return }
            self.stop(reason: "failed", details: error.localizedDescription)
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
            guard self.builder === workoutBuilder, self.isActive else { return }
            self.latestHeartRate = value
        }
    }
}

private enum CalibrationWorkoutError: LocalizedError {
    case collectionDidNotStart

    var errorDescription: String? {
        "Workout collection did not start."
    }
}
