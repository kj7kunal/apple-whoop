import Combine
import Foundation

@MainActor
final class StudyStore: ObservableObject {
    @Published private(set) var isLoaded = false
    @Published private(set) var participantID: String = "participant-local"
    @Published private(set) var labels: [ReadinessLabel] = []
    @Published private(set) var calibrationBlocks: [CalibrationBlock] = []
    @Published private(set) var calibrationEvents: [CalibrationEvent] = []

    private static let storeSchemaVersion = 1
    private static let appDirectoryName = "ValidationCompanion"

    private let encoder = JSONEncoder()
    private let decoder = JSONDecoder()

    init() {
        encoder.dateEncodingStrategy = .iso8601
        decoder.dateDecodingStrategy = .iso8601
    }

    func load() async {
        guard !isLoaded else { return }

        if let storedParticipantID = readStringIfPresent(name: "participant_id.txt") {
            participantID = storedParticipantID
        } else if participantID == "participant-local" {
            participantID = "participant-\(UUID().uuidString.prefix(8))"
        }

        labels = Self.mergeLabels(
            existing: readArrayIfPresent(ReadinessLabel.self, name: "readiness_labels.json"),
            incoming: labels
        )
        calibrationBlocks = Self.mergeBlocks(
            existing: readArrayIfPresent(CalibrationBlock.self, name: "calibration_blocks.json"),
            incoming: calibrationBlocks
        )
        calibrationEvents = Self.mergeEvents(
            existing: readArrayIfPresent(CalibrationEvent.self, name: "calibration_events.json"),
            incoming: calibrationEvents
        )
        isLoaded = true
        persist()
    }

    func saveLabel(_ label: ReadinessLabel) {
        let sameDayIndex = labels.firstIndex {
            $0.participantID == label.participantID && $0.date == label.date
        }
        if let index = labels.firstIndex(where: { $0.id == label.id }) ?? sameDayIndex {
            var replacement = label
            replacement.id = labels[index].id
            replacement.createdAt = labels[index].createdAt
            labels[index] = replacement
        } else {
            labels.append(label)
        }
        labels = Self.mergeLabels(existing: labels, incoming: [])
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

    func eraseStudyData() {
        do {
            let url = try directory()
            try FileManager.default.removeItem(at: url)
        } catch {
            let nsError = error as NSError
            if nsError.domain != NSCocoaErrorDomain || nsError.code != NSFileNoSuchFileError {
                print("StudyStore erase error: \(error)")
            }
        }

        participantID = "participant-\(UUID().uuidString.prefix(8))"
        labels = []
        calibrationBlocks = []
        calibrationEvents = []
        isLoaded = true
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
            try writeString(participantID, name: "participant_id.txt")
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
        ).appendingPathComponent(Self.appDirectoryName, isDirectory: true)
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        applyPrivacyAttributes(to: url, isDirectory: true)
        return url
    }

    private func readArrayIfPresent<T: Codable>(_ type: T.Type, name: String) -> [T] {
        do {
            let url = try directory().appendingPathComponent(name)
            guard FileManager.default.fileExists(atPath: url.path) else { return [] }
            let data = try Data(contentsOf: url)
            if let envelope = try? decoder.decode(PersistedArrayEnvelope<T>.self, from: data) {
                return envelope.values
            }
            return try decoder.decode([T].self, from: data)
        } catch {
            print("StudyStore skipped \(name): \(error)")
            return []
        }
    }

    private func writeJSON<T: Codable>(_ value: [T], name: String) throws {
        let url = try directory().appendingPathComponent(name)
        try writeEnvelope(value, to: url)
        applyPrivacyAttributes(to: url, isDirectory: false)
    }

    private func writeEnvelope<T: Codable>(_ values: [T], to url: URL) throws {
        let envelope = PersistedArrayEnvelope(
            schemaVersion: Self.storeSchemaVersion,
            updatedAt: Date(),
            values: values
        )
        try encoder.encode(envelope).write(to: url, options: .atomic)
    }

    private func readStringIfPresent(name: String) -> String? {
        do {
            let url = try directory().appendingPathComponent(name)
            guard FileManager.default.fileExists(atPath: url.path) else { return nil }
            return try String(contentsOf: url, encoding: .utf8).trimmingCharacters(in: .whitespacesAndNewlines)
        } catch {
            print("StudyStore skipped \(name): \(error)")
            return nil
        }
    }

    private func writeString(_ value: String, name: String) throws {
        let url = try directory().appendingPathComponent(name)
        try value.write(to: url, atomically: true, encoding: .utf8)
        applyPrivacyAttributes(to: url, isDirectory: false)
    }

    private func applyPrivacyAttributes(to url: URL, isDirectory: Bool) {
        var protectedURL = url
        var resourceValues = URLResourceValues()
        resourceValues.isExcludedFromBackup = true
        try? protectedURL.setResourceValues(resourceValues)

        #if os(iOS)
        try? FileManager.default.setAttributes(
            [.protectionKey: FileProtectionType.completeUntilFirstUserAuthentication],
            ofItemAtPath: url.path
        )
        #endif

        if isDirectory {
            try? FileManager.default.setAttributes(
                [.posixPermissions: NSNumber(value: Int16(0o700))],
                ofItemAtPath: url.path
            )
        }
    }

    private static func mergeLabels(existing: [ReadinessLabel], incoming: [ReadinessLabel]) -> [ReadinessLabel] {
        var byDate: [String: ReadinessLabel] = [:]
        for label in existing + incoming {
            let key = "\(label.participantID)|\(label.date)"
            if let current = byDate[key] {
                byDate[key] = newestLabel(current, label)
            } else {
                byDate[key] = label
            }
        }
        return byDate.values.sorted { $0.labelTimestamp < $1.labelTimestamp }
    }

    private static func newestLabel(_ lhs: ReadinessLabel, _ rhs: ReadinessLabel) -> ReadinessLabel {
        if lhs.updatedAt != rhs.updatedAt {
            return lhs.updatedAt > rhs.updatedAt ? lhs : rhs
        }
        return lhs.labelTimestamp > rhs.labelTimestamp ? lhs : rhs
    }

    private static func mergeBlocks(existing: [CalibrationBlock], incoming: [CalibrationBlock]) -> [CalibrationBlock] {
        var byID: [UUID: CalibrationBlock] = [:]
        for block in existing + incoming {
            if let current = byID[block.id] {
                byID[block.id] = current.updatedAt >= block.updatedAt ? current : block
            } else {
                byID[block.id] = block
            }
        }
        return byID.values.sorted { $0.plannedStart < $1.plannedStart }
    }

    private static func mergeEvents(existing: [CalibrationEvent], incoming: [CalibrationEvent]) -> [CalibrationEvent] {
        var events: [CalibrationEvent] = []
        for event in (existing + incoming).sorted(by: { $0.timestamp < $1.timestamp }) {
            if events.contains(where: { $0.isSameWatchEvent(as: event) }) {
                continue
            }
            events.append(event)
        }
        return events
    }
}

private struct PersistedArrayEnvelope<Value: Codable>: Codable {
    var schemaVersion: Int
    var updatedAt: Date
    var values: [Value]
}

private extension CalibrationEvent {
    func isSameWatchEvent(as other: CalibrationEvent) -> Bool {
        calibrationBlockID == other.calibrationBlockID
            && eventType == other.eventType
            && timestamp == other.timestamp
            && details == other.details
            && workoutUUID == other.workoutUUID
    }
}
