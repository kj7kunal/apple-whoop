import Foundation

enum CalibrationContext: String, Codable, CaseIterable, Identifiable {
    case morningRest = "morning_rest"
    case daytimeNormal = "daytime_normal"
    case eveningRest = "evening_rest"
    case actualWorkout = "actual_workout"

    var id: String { rawValue }

    var title: String {
        switch self {
        case .morningRest: return "Morning Rest"
        case .daytimeNormal: return "Daytime Normal"
        case .eveningRest: return "Evening Rest"
        case .actualWorkout: return "Actual Workout"
        }
    }

    var defaultMinutes: Int {
        switch self {
        case .daytimeNormal: return 45
        default: return 20
        }
    }
}

enum CalibrationStatus: String, Codable {
    case scheduled
    case started
    case stopped
    case autoStopped = "auto_stopped"
    case skipped
    case abandoned
    case failed
}

struct ReadinessLabel: Codable, Identifiable {
    var id: UUID = UUID()
    var participantID: String
    var date: String
    var readiness1To5: Int
    var soreness1To5: Int
    var sleepQuality1To5: Int
    var stress1To5: Int
    var illnessFlag: Bool
    var alcoholFlag: Bool
    var caffeineFlag: Bool
    var travelFlag: Bool
    var lateMealFlag: Bool
    var notes: String
    var labelTimestamp: Date
    var wakeTime: Date?
    var timezoneID: String
    var createdAt: Date
    var updatedAt: Date
}

struct CalibrationBlock: Codable, Identifiable {
    var id: UUID
    var participantID: String
    var context: CalibrationContext
    var plannedStart: Date
    var plannedDurationMinutes: Int
    var actualStart: Date?
    var actualEnd: Date?
    var status: CalibrationStatus
    var workoutUUID: UUID?
    var notes: String
    var createdAt: Date
    var updatedAt: Date
}

struct CalibrationEvent: Codable, Identifiable {
    var id: UUID = UUID()
    var calibrationBlockID: UUID
    var eventType: String
    var timestamp: Date
    var details: String
    var workoutUUID: UUID? = nil
}

struct PermissionSnapshot: Codable {
    var healthKitRequested: Bool
    var notificationRequested: Bool
    var healthKitAvailable: Bool
    var generatedAt: Date
}

struct StudyManifest: Codable {
    var schemaVersion: String
    var appBuild: String
    var generatedAt: Date
    var participantID: String
    var timezoneID: String
    var files: [String]
}

enum StudyCSV {
    static func escape(_ value: String) -> String {
        if value.contains(",") || value.contains("\"") || value.contains("\n") {
            return "\"\(value.replacingOccurrences(of: "\"", with: "\"\""))\""
        }
        return value
    }

    static func row(_ values: [String]) -> String {
        values.map(escape).joined(separator: ",")
    }
}

extension Date {
    var studyISOString: String {
        ISO8601DateFormatter.studyFormatter.string(from: self)
    }
}

extension ISO8601DateFormatter {
    static let studyFormatter: ISO8601DateFormatter = {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return formatter
    }()
}
