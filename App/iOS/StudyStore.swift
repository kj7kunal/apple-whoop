import Combine
import Foundation

@MainActor
final class StudyStore: ObservableObject {
    @Published private(set) var participantID: String = "participant-local"
    @Published private(set) var labels: [ReadinessLabel] = []
    @Published private(set) var calibrationBlocks: [CalibrationBlock] = []
    @Published private(set) var calibrationEvents: [CalibrationEvent] = []

    private let encoder = JSONEncoder()
    private let decoder = JSONDecoder()

    init() {
        encoder.dateEncodingStrategy = .iso8601
        decoder.dateDecodingStrategy = .iso8601
    }

    func load() async {
        do {
            participantID = try readString(name: "participant_id.txt") ?? "participant-\(UUID().uuidString.prefix(8))"
            if try readString(name: "participant_id.txt") == nil {
                try writeString(participantID, name: "participant_id.txt")
            }
            labels = try readJSON([ReadinessLabel].self, name: "readiness_labels.json") ?? []
            calibrationBlocks = try readJSON([CalibrationBlock].self, name: "calibration_blocks.json") ?? []
            calibrationEvents = try readJSON([CalibrationEvent].self, name: "calibration_events.json") ?? []
        } catch {
            print("StudyStore load error: \(error)")
        }
    }

    func saveLabel(_ label: ReadinessLabel) {
        if let index = labels.firstIndex(where: { $0.id == label.id }) {
            labels[index] = label
        } else {
            labels.append(label)
        }
        persist()
    }

    func upsertBlock(_ block: CalibrationBlock) {
        if let index = calibrationBlocks.firstIndex(where: { $0.id == block.id }) {
            calibrationBlocks[index] = block
        } else {
            calibrationBlocks.append(block)
        }
        persist()
    }

    func appendEvent(_ event: CalibrationEvent) {
        calibrationEvents.append(event)
        persist()
    }

    func makeScheduledBlock(context: CalibrationContext, plannedStart: Date = Date()) -> CalibrationBlock {
        CalibrationBlock(
            id: UUID(),
            participantID: participantID,
            context: context,
            plannedStart: plannedStart,
            plannedDurationMinutes: context.defaultMinutes,
            actualStart: nil,
            actualEnd: nil,
            status: .scheduled,
            workoutUUID: nil,
            notes: "",
            createdAt: Date(),
            updatedAt: Date()
        )
    }

    func exportReadinessLabelsCSV() -> String {
        var rows = [
            StudyCSV.row([
                "date", "readiness_1_5", "label_id", "participant_id", "label_timestamp",
                "wake_time", "timezone_id", "soreness_1_5", "sleep_quality_1_5",
                "stress_1_5", "illness_flag", "alcohol_flag", "caffeine_flag",
                "travel_flag", "late_meal_flag", "notes", "created_at", "updated_at"
            ])
        ]
        rows += labels.sorted { $0.labelTimestamp < $1.labelTimestamp }.map { label in
            StudyCSV.row([
                label.date,
                String(label.readiness1To5),
                label.id.uuidString,
                label.participantID,
                label.labelTimestamp.studyISOString,
                label.wakeTime?.studyISOString ?? "",
                label.timezoneID,
                String(label.soreness1To5),
                String(label.sleepQuality1To5),
                String(label.stress1To5),
                label.illnessFlag ? "1" : "0",
                label.alcoholFlag ? "1" : "0",
                label.caffeineFlag ? "1" : "0",
                label.travelFlag ? "1" : "0",
                label.lateMealFlag ? "1" : "0",
                label.notes,
                label.createdAt.studyISOString,
                label.updatedAt.studyISOString
            ])
        }
        return rows.joined(separator: "\n") + "\n"
    }

    func exportCalibrationBlocksCSV() -> String {
        var rows = [
            StudyCSV.row([
                "calibration_block_id", "participant_id", "context", "planned_start",
                "planned_duration_minutes", "actual_start", "actual_end", "status",
                "workout_uuid", "notes", "created_at", "updated_at"
            ])
        ]
        rows += calibrationBlocks.sorted { $0.plannedStart < $1.plannedStart }.map { block in
            StudyCSV.row([
                block.id.uuidString,
                block.participantID,
                block.context.rawValue,
                block.plannedStart.studyISOString,
                String(block.plannedDurationMinutes),
                block.actualStart?.studyISOString ?? "",
                block.actualEnd?.studyISOString ?? "",
                block.status.rawValue,
                block.workoutUUID?.uuidString ?? "",
                block.notes,
                block.createdAt.studyISOString,
                block.updatedAt.studyISOString
            ])
        }
        return rows.joined(separator: "\n") + "\n"
    }

    func exportCalibrationEventsCSV() -> String {
        var rows = [StudyCSV.row(["event_id", "calibration_block_id", "event_type", "timestamp", "details", "workout_uuid"])]
        rows += calibrationEvents.sorted { $0.timestamp < $1.timestamp }.map { event in
            StudyCSV.row([
                event.id.uuidString,
                event.calibrationBlockID.uuidString,
                event.eventType,
                event.timestamp.studyISOString,
                event.details,
                event.workoutUUID?.uuidString ?? ""
            ])
        }
        return rows.joined(separator: "\n") + "\n"
    }

    private func persist() {
        do {
            try writeJSON(labels, name: "readiness_labels.json")
            try writeJSON(calibrationBlocks, name: "calibration_blocks.json")
            try writeJSON(calibrationEvents, name: "calibration_events.json")
        } catch {
            print("StudyStore persist error: \(error)")
        }
    }

    private func directory() throws -> URL {
        let url = try FileManager.default.url(
            for: .applicationSupportDirectory,
            in: .userDomainMask,
            appropriateFor: nil,
            create: true
        ).appendingPathComponent("ValidationCompanion", isDirectory: true)
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }

    private func readJSON<T: Decodable>(_ type: T.Type, name: String) throws -> T? {
        let url = try directory().appendingPathComponent(name)
        guard FileManager.default.fileExists(atPath: url.path) else { return nil }
        return try decoder.decode(type, from: Data(contentsOf: url))
    }

    private func writeJSON<T: Encodable>(_ value: T, name: String) throws {
        let url = try directory().appendingPathComponent(name)
        try encoder.encode(value).write(to: url, options: .atomic)
    }

    private func readString(name: String) throws -> String? {
        let url = try directory().appendingPathComponent(name)
        guard FileManager.default.fileExists(atPath: url.path) else { return nil }
        return try String(contentsOf: url, encoding: .utf8).trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private func writeString(_ value: String, name: String) throws {
        let url = try directory().appendingPathComponent(name)
        try value.write(to: url, atomically: true, encoding: .utf8)
    }
}
