import Combine
import Foundation
import WatchConnectivity

@MainActor
final class WatchMessageReceiver: NSObject, ObservableObject {
    @Published private(set) var lastMessage: String = "No watch messages"

    private weak var store: StudyStore?
    private var session: WCSession?

    func bind(store: StudyStore) {
        self.store = store
        guard WCSession.isSupported() else {
            lastMessage = "WatchConnectivity unavailable"
            return
        }
        let session = WCSession.default
        self.session = session
        session.delegate = self
        session.activate()
    }

    private func handle(payload: [String: Any]) {
        guard payload["kind"] as? String == "calibration_event" else { return }
        guard let idText = payload["calibration_block_id"] as? String,
              let blockID = UUID(uuidString: idText) else { return }
        let timestamp = Self.parseTimestamp(payload["timestamp"] as? String) ?? Date()
        let workoutUUID = Self.parseUUID(payload["workout_uuid"] as? String)
        let event = CalibrationEvent(
            calibrationBlockID: blockID,
            eventType: payload["event_type"] as? String ?? "unknown",
            timestamp: timestamp,
            details: payload["details"] as? String ?? "",
            workoutUUID: workoutUUID
        )
        if event.eventType == "started", let context = CalibrationContext(rawValue: event.details) {
            let now = event.timestamp
            let block = CalibrationBlock(
                id: blockID,
                participantID: store?.participantID ?? "participant-local",
                context: context,
                plannedStart: now,
                plannedDurationMinutes: context.defaultMinutes,
                actualStart: now,
                actualEnd: nil,
                status: .started,
                workoutUUID: nil,
                notes: "Started from watch",
                createdAt: now,
                updatedAt: now
            )
            store?.upsertBlock(block)
        } else if ["manual_stop", "auto_stopped", "failed"].contains(event.eventType),
                  var block = store?.calibrationBlocks.first(where: { $0.id == blockID }) {
            block.actualEnd = event.timestamp
            block.status = event.eventType == "auto_stopped" ? .autoStopped : (event.eventType == "failed" ? .failed : .stopped)
            if let workoutUUID {
                block.workoutUUID = workoutUUID
            }
            block.updatedAt = event.timestamp
            store?.upsertBlock(block)
        }
        store?.appendEvent(event)
        lastMessage = "\(event.eventType) \(blockID.uuidString.prefix(8))"
    }

    private static func parseTimestamp(_ text: String?) -> Date? {
        guard let text, !text.isEmpty else { return nil }
        return ISO8601DateFormatter.studyFormatter.date(from: text) ?? ISO8601DateFormatter().date(from: text)
    }

    private static func parseUUID(_ text: String?) -> UUID? {
        guard let text, !text.isEmpty else { return nil }
        return UUID(uuidString: text)
    }
}

extension WatchMessageReceiver: WCSessionDelegate {
    nonisolated func session(_ session: WCSession, activationDidCompleteWith activationState: WCSessionActivationState, error: Error?) {}

    nonisolated func sessionDidBecomeInactive(_ session: WCSession) {}

    nonisolated func sessionDidDeactivate(_ session: WCSession) {
        session.activate()
    }

    nonisolated func session(_ session: WCSession, didReceiveMessage message: [String: Any]) {
        Task { @MainActor in
            self.handle(payload: message)
        }
    }

    nonisolated func session(_ session: WCSession, didReceiveUserInfo userInfo: [String: Any] = [:]) {
        Task { @MainActor in
            self.handle(payload: userInfo)
        }
    }
}
