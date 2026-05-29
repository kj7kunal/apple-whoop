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
        guard let store else { return }
        let timestamp = Self.parseTimestamp(payload["timestamp"] as? String) ?? Date()
        let workoutUUID = Self.parseUUID(payload["workout_uuid"] as? String)
        let event = CalibrationEvent(
            calibrationBlockID: blockID,
            eventType: payload["event_type"] as? String ?? "unknown",
            timestamp: timestamp,
            details: Self.cappedDetails(payload["details"] as? String),
            workoutUUID: workoutUUID
        )

        if store.calibrationEvents.contains(where: { Self.isSameWatchEvent($0, event) }) {
            lastMessage = "Duplicate \(event.eventType) \(blockID.uuidString.prefix(8))"
            return
        }

        let relatedEvents = store.calibrationEvents.filter {
            $0.calibrationBlockID == blockID
        } + [event]
        let existingBlock = store.calibrationBlocks.first { $0.id == blockID }
        store.upsertBlock(Self.reconciledBlock(
            id: blockID,
            participantID: store.participantID,
            existing: existingBlock,
            events: relatedEvents
        ))
        store.appendEvent(event)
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

    private static func cappedDetails(_ text: String?) -> String {
        String((text ?? "").prefix(500))
    }

    private static func reconciledBlock(
        id: UUID,
        participantID: String,
        existing: CalibrationBlock?,
        events: [CalibrationEvent]
    ) -> CalibrationBlock {
        let sortedEvents = events.sorted { $0.timestamp < $1.timestamp }
        let startEvent = sortedEvents.first { $0.eventType == "started" }
        let terminalEvent = sortedEvents.last { Self.status(for: $0.eventType)?.isTerminal == true }
        let context = existing?.context ?? context(from: sortedEvents) ?? .daytimeNormal
        let firstEventTime = sortedEvents.first?.timestamp ?? Date()
        let lastEventTime = sortedEvents.last?.timestamp ?? firstEventTime
        let resolvedStatus = terminalEvent.flatMap { Self.status(for: $0.eventType)?.status }
            ?? (startEvent == nil ? existing?.status : .started)
            ?? .scheduled
        let workoutUUID = existing?.workoutUUID
            ?? terminalEvent?.workoutUUID
            ?? sortedEvents.last(where: { $0.workoutUUID != nil })?.workoutUUID

        return CalibrationBlock(
            id: id,
            participantID: existing?.participantID ?? participantID,
            context: context,
            plannedStart: existing?.plannedStart ?? startEvent?.timestamp ?? firstEventTime,
            plannedDurationMinutes: existing?.plannedDurationMinutes ?? context.defaultMinutes,
            actualStart: existing?.actualStart ?? startEvent?.timestamp,
            actualEnd: terminalEvent?.timestamp ?? existing?.actualEnd,
            status: resolvedStatus,
            workoutUUID: workoutUUID,
            notes: existing?.notes.isEmpty == false ? existing?.notes ?? "" : notes(for: sortedEvents),
            createdAt: min(existing?.createdAt ?? firstEventTime, firstEventTime),
            updatedAt: max(existing?.updatedAt ?? lastEventTime, lastEventTime)
        )
    }

    private static func context(from events: [CalibrationEvent]) -> CalibrationContext? {
        events.lazy.compactMap { CalibrationContext(rawValue: $0.details) }.first
    }

    private static func notes(for events: [CalibrationEvent]) -> String {
        events.contains { $0.eventType == "started" } ? "Started from watch" : "Reconciled from watch events"
    }

    private static func status(for eventType: String) -> (status: CalibrationStatus, isTerminal: Bool)? {
        switch eventType {
        case "started":
            return (.started, false)
        case "manual_stop", "stopped":
            return (.stopped, true)
        case "auto_stopped":
            return (.autoStopped, true)
        case "failed":
            return (.failed, true)
        case "abandoned":
            return (.abandoned, true)
        case "skipped":
            return (.skipped, true)
        default:
            return nil
        }
    }

    private static func isSameWatchEvent(_ lhs: CalibrationEvent, _ rhs: CalibrationEvent) -> Bool {
        lhs.calibrationBlockID == rhs.calibrationBlockID
            && lhs.eventType == rhs.eventType
            && lhs.timestamp == rhs.timestamp
            && lhs.details == rhs.details
            && lhs.workoutUUID == rhs.workoutUUID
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
