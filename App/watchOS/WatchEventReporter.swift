import Foundation
import WatchConnectivity

final class WatchEventReporter: NSObject, WCSessionDelegate, @unchecked Sendable {
    private let session: WCSession?

    override init() {
        if WCSession.isSupported() {
            session = WCSession.default
        } else {
            session = nil
        }
        super.init()
        session?.delegate = self
        session?.activate()
    }

    func send(eventType: String, blockID: UUID?, details: String, workoutUUID: UUID? = nil, timestamp: Date = Date()) {
        guard let session else { return }
        let payload: [String: Any] = [
            "kind": "calibration_event",
            "event_type": eventType,
            "calibration_block_id": blockID?.uuidString ?? "",
            "workout_uuid": workoutUUID?.uuidString ?? "",
            "details": details,
            "timestamp": timestamp.studyISOString
        ]
        if session.isReachable {
            session.sendMessage(payload, replyHandler: nil) { [weak session] _ in
                session?.transferUserInfo(payload)
            }
        } else {
            session.transferUserInfo(payload)
        }
    }

    func session(_ session: WCSession, activationDidCompleteWith activationState: WCSessionActivationState, error: Error?) {}
}
