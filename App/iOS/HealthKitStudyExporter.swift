import Combine
import Foundation
import HealthKit
import UserNotifications

@MainActor
final class HealthKitStudyExporter: ObservableObject {
    @Published private(set) var lastExportURL: URL?
    @Published private(set) var statusMessage = "Not exported"
    @Published private(set) var isExporting = false

    private let healthStore = HKHealthStore()

    var isHealthDataAvailable: Bool {
        HKHealthStore.isHealthDataAvailable()
    }

    func requestAuthorization() async {
        guard isHealthDataAvailable else {
            statusMessage = "HealthKit is not available on this device."
            return
        }

        do {
            try await healthStore.requestAuthorization(toShare: shareTypes, read: readTypes)
            statusMessage = "HealthKit permission requested."
        } catch {
            statusMessage = "HealthKit authorization failed: \(error.localizedDescription)"
        }
    }

    func exportBundle(store: StudyStore) async {
        guard !isExporting else {
            statusMessage = "Export already in progress."
            return
        }

        isExporting = true
        defer { isExporting = false }

        do {
            let generatedAt = Date()
            let output = try makeOutputDirectory(generatedAt: generatedAt)
            let start = Calendar.current.date(byAdding: .day, value: -21, to: generatedAt) ?? generatedAt.addingTimeInterval(-21 * 86400)
            let end = generatedAt
            let ingestionRunID = "\(store.participantID)-\(Self.nanosecondTimestamp(generatedAt))-\(UUID().uuidString)"
            let workoutSamples = try await queryWorkouts(start: start, end: end)
            let rawSamples = try await exportRawSamples(
                start: start,
                end: end,
                participantID: store.participantID,
                ingestionRunID: ingestionRunID,
                blocks: store.calibrationBlocks,
                workouts: workoutSamples
            )
            let workouts = exportWorkouts(workoutSamples)
            let featureWindows = try await exportFeatureWindows(
                start: start,
                end: end,
                participantID: store.participantID,
                labels: store.labels,
                blocks: store.calibrationBlocks,
                workouts: workoutSamples
            )

            try rawSamples.write(to: output.appendingPathComponent("raw_samples.csv"), atomically: true, encoding: .utf8)
            try workouts.write(to: output.appendingPathComponent("workouts.csv"), atomically: true, encoding: .utf8)
            try store.exportCalibrationBlocksCSV().write(to: output.appendingPathComponent("calibration_blocks.csv"), atomically: true, encoding: .utf8)
            try store.exportCalibrationEventsCSV().write(to: output.appendingPathComponent("calibration_segments.csv"), atomically: true, encoding: .utf8)
            try "".write(to: output.appendingPathComponent("motion_windows.csv"), atomically: true, encoding: .utf8)
            try featureWindows.write(to: output.appendingPathComponent("feature_windows.csv"), atomically: true, encoding: .utf8)
            try store.exportReadinessLabelsCSV().write(to: output.appendingPathComponent("readiness_labels.csv"), atomically: true, encoding: .utf8)
            try await permissionsJSON(generatedAt: generatedAt, exportStart: start, exportEnd: end)
                .write(to: output.appendingPathComponent("permissions.json"), atomically: true, encoding: .utf8)

            let manifest = StudyManifest(
                schemaVersion: "study_bundle_v1",
                appBuild: Bundle.main.infoDictionary?["CFBundleVersion"] as? String ?? "local",
                generatedAt: generatedAt,
                participantID: store.participantID,
                timezoneID: TimeZone.current.identifier,
                files: [
                    "manifest.json", "raw_samples.csv", "workouts.csv", "calibration_blocks.csv",
                    "calibration_segments.csv", "motion_windows.csv", "feature_windows.csv",
                    "readiness_labels.csv", "permissions.json"
                ]
            )
            let manifestData = try JSONEncoder.studyEncoder.encode(manifest)
            try manifestData.write(to: output.appendingPathComponent("manifest.json"), options: .atomic)

            lastExportURL = output
            statusMessage = "Exported \(output.lastPathComponent)"
        } catch {
            statusMessage = "Export failed: \(error.localizedDescription)"
        }
    }

    func deleteLastExport() {
        guard let lastExportURL else {
            statusMessage = "No export to delete."
            return
        }
        do {
            try FileManager.default.removeItem(at: lastExportURL)
            self.lastExportURL = nil
            statusMessage = "Deleted last export bundle."
        } catch {
            statusMessage = "Export cleanup failed: \(error.localizedDescription)"
        }
    }

    private var readTypes: Set<HKObjectType> {
        var types: Set<HKObjectType> = [HKObjectType.workoutType()]
        [
            HKQuantityTypeIdentifier.heartRate,
            .heartRateVariabilitySDNN,
            .activeEnergyBurned,
            .stepCount,
            .restingHeartRate,
            .walkingHeartRateAverage,
            .respiratoryRate,
            .appleSleepingWristTemperature
        ].compactMap { HKObjectType.quantityType(forIdentifier: $0) }.forEach { types.insert($0) }
        if let sleep = HKObjectType.categoryType(forIdentifier: .sleepAnalysis) {
            types.insert(sleep)
        }
        return types
    }

    private var shareTypes: Set<HKSampleType> {
        [HKObjectType.workoutType()]
    }

    private func exportRawSamples(start: Date, end: Date, participantID: String, ingestionRunID: String, blocks: [CalibrationBlock], workouts: [HKWorkout]) async throws -> String {
        let sampleTypes = readTypes.compactMap { $0 as? HKSampleType }.filter { $0 != HKObjectType.workoutType() }
        var rows = [Self.rawSampleHeader]
        for sampleType in sampleTypes {
            let samples = try await querySamples(type: sampleType, start: start, end: end)
            rows += samples.map { rawSampleRow($0, participantID: participantID, ingestionRunID: ingestionRunID, blocks: blocks, workouts: workouts) }
        }
        return rows.joined(separator: "\n") + "\n"
    }

    private func exportFeatureWindows(start: Date, end: Date, participantID: String, labels: [ReadinessLabel], blocks: [CalibrationBlock], workouts: [HKWorkout]) async throws -> String {
        async let hrSamples = querySamples(type: HKObjectType.quantityType(forIdentifier: .heartRate)!, start: start, end: end)
        async let sdnnSamples = querySamples(type: HKObjectType.quantityType(forIdentifier: .heartRateVariabilitySDNN)!, start: start, end: end)
        async let energySamples = querySamples(type: HKObjectType.quantityType(forIdentifier: .activeEnergyBurned)!, start: start, end: end)
        async let stepSamples = querySamples(type: HKObjectType.quantityType(forIdentifier: .stepCount)!, start: start, end: end)
        let sleepType = HKObjectType.categoryType(forIdentifier: .sleepAnalysis)!
        async let sleepSamples = querySamples(type: sleepType, start: start, end: end)
        let hr = try await hrSamples
        let sdnn = try await sdnnSamples
        let energy = try await energySamples
        let steps = try await stepSamples
        let sleep = try await sleepSamples
        let values = FeatureWindowBuilder.makeRows(
            start: start,
            end: end,
            participantID: participantID,
            hrSamples: hr.compactMap { $0 as? HKQuantitySample },
            sdnnSamples: sdnn.compactMap { $0 as? HKQuantitySample },
            energySamples: energy.compactMap { $0 as? HKQuantitySample },
            stepSamples: steps.compactMap { $0 as? HKQuantitySample },
            sleepSamples: sleep.compactMap { $0 as? HKCategorySample },
            blocks: blocks,
            workouts: workouts,
            labels: labels
        )
        return values.joined(separator: "\n") + "\n"
    }

    private func exportWorkouts(_ workouts: [HKWorkout]) -> String {
        var rows = [StudyCSV.row(["workout_id", "activity_type", "start_utc", "end_utc", "duration_seconds", "source_name", "metadata_json"])]
        rows += workouts.map { workout in
            return StudyCSV.row([
                workout.uuid.uuidString,
                String(workout.workoutActivityType.rawValue),
                workout.startDate.studyISOString,
                workout.endDate.studyISOString,
                String(Int(workout.duration)),
                workout.sourceRevision.source.name,
                Self.metadataString(workout.metadata)
            ])
        }
        return rows.joined(separator: "\n") + "\n"
    }

    private func queryWorkouts(start: Date, end: Date) async throws -> [HKWorkout] {
        let samples = try await querySamples(type: HKObjectType.workoutType(), start: start, end: end)
        return samples.compactMap { $0 as? HKWorkout }
    }

    private func querySamples(type: HKSampleType, start: Date, end: Date) async throws -> [HKSample] {
        try await withCheckedThrowingContinuation { continuation in
            let predicate = HKQuery.predicateForSamples(withStart: start, end: end)
            let sort = NSSortDescriptor(key: HKSampleSortIdentifierStartDate, ascending: true)
            let query = HKSampleQuery(sampleType: type, predicate: predicate, limit: HKObjectQueryNoLimit, sortDescriptors: [sort]) { _, samples, error in
                if let error {
                    continuation.resume(throwing: error)
                } else {
                    continuation.resume(returning: samples ?? [])
                }
            }
            healthStore.execute(query)
        }
    }

    private func rawSampleRow(_ sample: HKSample, participantID: String, ingestionRunID: String, blocks: [CalibrationBlock], workouts: [HKWorkout]) -> String {
        let typeID = sample.sampleType.identifier
        let normalized = Self.normalizedType(typeID)
        let valueAndUnit = Self.valueAndUnit(sample)
        let calibrationBlockID = Self.calibrationBlockID(sample.metadata, sample: sample, blocks: blocks, workouts: workouts)
        let workoutID = Self.workoutID(sample: sample, calibrationBlockID: calibrationBlockID, blocks: blocks, workouts: workouts)
        return StudyCSV.row([
            "study_bundle_v1",
            participantID,
            ingestionRunID,
            "healthkit_query",
            sample.uuid.uuidString,
            sample.uuid.uuidString,
            typeID,
            normalized,
            valueAndUnit.value,
            valueAndUnit.unit,
            sample.startDate.studyISOString,
            sample.endDate.studyISOString,
            sample.startDate.studyLocalISOString,
            sample.endDate.studyLocalISOString,
            TimeZone.current.identifier,
            String(TimeZone.current.secondsFromGMT(for: sample.startDate) / 60),
            "",
            sample.sourceRevision.source.name,
            sample.sourceRevision.source.bundleIdentifier,
            sample.sourceRevision.version ?? "",
            sample.device?.name ?? "",
            Self.metadataString(sample.metadata),
            "0",
            "",
            workoutID,
            calibrationBlockID,
            "{}",
            Date().studyISOString
        ])
    }

    private func permissionsJSON(generatedAt: Date, exportStart: Date, exportEnd: Date) async throws -> String {
        let notificationSettings = await UNUserNotificationCenter.current().notificationSettings()
        let snapshot = PermissionsAuditSnapshot(
            schemaVersion: "permissions_v1",
            generatedAt: generatedAt,
            exportScopeStart: exportStart,
            exportScopeEnd: exportEnd,
            timezoneID: TimeZone.current.identifier,
            healthKitAvailable: isHealthDataAvailable,
            readTypeAuthorizations: authorizationRows(for: readTypes),
            shareTypeAuthorizations: authorizationRows(for: Set(shareTypes.map { $0 as HKObjectType })),
            notificationRequested: true,
            notificationAuthorizationStatus: Self.notificationStatusString(notificationSettings.authorizationStatus)
        )
        let data = try JSONEncoder.studyEncoder.encode(snapshot)
        return String(data: data, encoding: .utf8) ?? "{}"
    }

    private func makeOutputDirectory(generatedAt: Date) throws -> URL {
        let base = FileManager.default.temporaryDirectory.appendingPathComponent("apple-whoop-study-exports", isDirectory: true)
        try FileManager.default.createDirectory(at: base, withIntermediateDirectories: true)
        let dir = base.appendingPathComponent("study-bundle-\(Self.nanosecondTimestamp(generatedAt))-\(UUID().uuidString.lowercased())", isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }

    private func authorizationRows(for types: Set<HKObjectType>) -> [HealthKitAuthorizationAudit] {
        types.sorted { $0.identifier < $1.identifier }.map { type in
            HealthKitAuthorizationAudit(
                identifier: type.identifier,
                authorizationStatus: Self.healthKitStatusString(healthStore.authorizationStatus(for: type))
            )
        }
    }

    private static func nanosecondTimestamp(_ date: Date) -> Int64 {
        Int64((date.timeIntervalSince1970 * 1_000_000_000).rounded())
    }

    private static func healthKitStatusString(_ status: HKAuthorizationStatus) -> String {
        switch status {
        case .notDetermined:
            return "not_determined"
        case .sharingDenied:
            return "sharing_denied"
        case .sharingAuthorized:
            return "sharing_authorized"
        @unknown default:
            return "unknown"
        }
    }

    private static func notificationStatusString(_ status: UNAuthorizationStatus) -> String {
        switch status {
        case .notDetermined:
            return "not_determined"
        case .denied:
            return "denied"
        case .authorized:
            return "authorized"
        case .provisional:
            return "provisional"
        case .ephemeral:
            return "ephemeral"
        @unknown default:
            return "unknown"
        }
    }

    private static let rawSampleHeader = StudyCSV.row([
        "schema_version", "participant_id", "ingestion_run_id", "ingestion_source",
        "sample_id", "hk_uuid", "raw_type_identifier", "sample_type", "value", "unit",
        "start_utc", "end_utc", "start_local", "end_local", "timezone_id",
        "timezone_offset_minutes", "creation_date_utc", "source_name", "source_bundle_id",
        "source_version", "device", "metadata_json", "is_deleted", "deleted_at_utc",
        "workout_id", "calibration_block_id", "quality_flags_json", "ingested_at"
    ])

    nonisolated static let featureWindowHeader = StudyCSV.row([
        "window_start", "window_minutes", "hr_last", "hr_dt_minutes", "sdnn_last",
        "sdnn_dt_minutes", "active_energy_sum", "steps_sum", "is_sleep", "sleep_stage",
        "is_workout", "circadian_sin", "circadian_cos", "hr_density_24h",
        "sdnn_density_24h", "sleep_minutes_24h", "data_quality", "window_end",
        "local_date", "features_as_of", "participant_id", "available_in_production",
        "feature_schema_version", "label_timestamp"
    ])

    private static func normalizedType(_ identifier: String) -> String {
        switch identifier {
        case HKQuantityTypeIdentifier.heartRate.rawValue: return "heart_rate"
        case HKQuantityTypeIdentifier.heartRateVariabilitySDNN.rawValue: return "hrv_sdnn"
        case HKQuantityTypeIdentifier.activeEnergyBurned.rawValue: return "active_energy"
        case HKQuantityTypeIdentifier.stepCount.rawValue: return "steps"
        case HKQuantityTypeIdentifier.restingHeartRate.rawValue: return "resting_heart_rate"
        case HKQuantityTypeIdentifier.walkingHeartRateAverage.rawValue: return "walking_heart_rate"
        case HKQuantityTypeIdentifier.respiratoryRate.rawValue: return "respiratory_rate"
        case HKQuantityTypeIdentifier.appleSleepingWristTemperature.rawValue: return "wrist_temperature"
        case HKCategoryTypeIdentifier.sleepAnalysis.rawValue: return "sleep"
        default: return identifier
        }
    }

    private static func valueAndUnit(_ sample: HKSample) -> (value: String, unit: String) {
        if let quantity = sample as? HKQuantitySample {
            let unit: HKUnit
            switch quantity.quantityType.identifier {
            case HKQuantityTypeIdentifier.heartRate.rawValue,
                 HKQuantityTypeIdentifier.restingHeartRate.rawValue,
                 HKQuantityTypeIdentifier.walkingHeartRateAverage.rawValue:
                unit = HKUnit.count().unitDivided(by: .minute())
            case HKQuantityTypeIdentifier.heartRateVariabilitySDNN.rawValue:
                unit = .secondUnit(with: .milli)
            case HKQuantityTypeIdentifier.activeEnergyBurned.rawValue:
                unit = .kilocalorie()
            case HKQuantityTypeIdentifier.stepCount.rawValue:
                unit = .count()
            case HKQuantityTypeIdentifier.appleSleepingWristTemperature.rawValue:
                unit = .degreeCelsius()
            default:
                unit = quantity.quantityType.defaultUnit
            }
            return (String(quantity.quantity.doubleValue(for: unit)), unit.unitString)
        }
        if let category = sample as? HKCategorySample {
            if category.categoryType.identifier == HKCategoryTypeIdentifier.sleepAnalysis.rawValue {
                return (normalizedSleepValue(category.value), "")
            }
            return (String(category.value), "")
        }
        return ("", "")
    }

    private static func metadataString(_ metadata: [String: Any]?) -> String {
        guard let metadata, JSONSerialization.isValidJSONObject(metadata) else { return "{}" }
        guard let data = try? JSONSerialization.data(withJSONObject: metadata, options: [.sortedKeys]),
              let text = String(data: data, encoding: .utf8) else { return "{}" }
        return text
    }

    private static func calibrationBlockID(_ metadata: [String: Any]?, sample: HKSample, blocks: [CalibrationBlock], workouts: [HKWorkout]) -> String {
        if let id = metadataString(metadata, key: "calibration_block_id") {
            return id
        }
        if let blockID = blocks.first(where: { block in
            guard let start = block.actualStart, let end = block.actualEnd else { return false }
            return sample.startDate < end && sample.endDate > start
        })?.id.uuidString {
            return blockID
        }
        if let workout = overlappingWorkout(sample, workouts: workouts),
           let id = metadataString(workout.metadata, key: "calibration_block_id") {
            return id
        }
        return ""
    }

    private static func workoutID(sample: HKSample, calibrationBlockID: String, blocks: [CalibrationBlock], workouts: [HKWorkout]) -> String {
        if let block = blocks.first(where: { $0.id.uuidString == calibrationBlockID }),
           let workoutUUID = block.workoutUUID {
            return workoutUUID.uuidString
        }
        return overlappingWorkout(sample, workouts: workouts)?.uuid.uuidString ?? ""
    }

    private static func overlappingWorkout(_ sample: HKSample, workouts: [HKWorkout]) -> HKWorkout? {
        workouts.first { workout in
            sample.startDate < workout.endDate && sample.endDate > workout.startDate
        }
    }

    private static func metadataString(_ metadata: [String: Any]?, key: String) -> String? {
        guard let value = metadata?[key] else { return nil }
        if let text = value as? String, !text.isEmpty {
            return text
        }
        if let text = value as? NSString, text.length > 0 {
            return text as String
        }
        return nil
    }

    nonisolated static func normalizedSleepValue(_ value: Int) -> String {
        switch value {
        case HKCategoryValueSleepAnalysis.asleepCore.rawValue:
            return "asleep_core"
        case HKCategoryValueSleepAnalysis.asleepDeep.rawValue:
            return "asleep_deep"
        case HKCategoryValueSleepAnalysis.asleepREM.rawValue:
            return "asleep_rem"
        case HKCategoryValueSleepAnalysis.asleepUnspecified.rawValue:
            return "asleep_unspecified"
        case HKCategoryValueSleepAnalysis.awake.rawValue:
            return "awake"
        case HKCategoryValueSleepAnalysis.inBed.rawValue:
            return "in_bed"
        default:
            return String(value)
        }
    }
}

private struct PermissionsAuditSnapshot: Encodable {
    var schemaVersion: String
    var generatedAt: Date
    var exportScopeStart: Date
    var exportScopeEnd: Date
    var timezoneID: String
    var healthKitAvailable: Bool
    var readTypeAuthorizations: [HealthKitAuthorizationAudit]
    var shareTypeAuthorizations: [HealthKitAuthorizationAudit]
    var notificationRequested: Bool
    var notificationAuthorizationStatus: String

    enum CodingKeys: String, CodingKey {
        case schemaVersion = "schema_version"
        case generatedAt = "generated_at"
        case exportScopeStart = "export_scope_start"
        case exportScopeEnd = "export_scope_end"
        case timezoneID = "timezone_id"
        case healthKitAvailable = "healthkit_available"
        case readTypeAuthorizations = "read_type_authorizations"
        case shareTypeAuthorizations = "share_type_authorizations"
        case notificationRequested = "notification_requested"
        case notificationAuthorizationStatus = "notification_authorization_status"
    }
}

private struct HealthKitAuthorizationAudit: Encodable {
    var identifier: String
    var authorizationStatus: String

    enum CodingKeys: String, CodingKey {
        case identifier
        case authorizationStatus = "authorization_status"
    }
}

private enum FeatureWindowBuilder {
    static func makeRows(
        start: Date,
        end: Date,
        participantID: String,
        hrSamples: [HKQuantitySample],
        sdnnSamples: [HKQuantitySample],
        energySamples: [HKQuantitySample],
        stepSamples: [HKQuantitySample],
        sleepSamples: [HKCategorySample],
        blocks: [CalibrationBlock],
        workouts: [HKWorkout],
        labels: [ReadinessLabel],
        windowMinutes: Int = 15
    ) -> [String] {
        var rows = [HealthKitStudyExporter.featureWindowHeader]
        var current = floor(date: start, windowMinutes: windowMinutes)
        let end = ceil(date: end, windowMinutes: windowMinutes)
        var lastHR: HKQuantitySample?
        var lastSDNN: HKQuantitySample?
        var hrIndex = 0
        var sdnnIndex = 0
        let sortedHR = hrSamples.sorted { $0.startDate < $1.startDate }
        let sortedSDNN = sdnnSamples.sorted { $0.startDate < $1.startDate }
        let latestLabelByDate = latestLabelByDate(labels)
        while current < end {
            let windowEnd = Calendar.current.date(byAdding: .minute, value: windowMinutes, to: current) ?? current.addingTimeInterval(TimeInterval(windowMinutes * 60))
            while hrIndex < sortedHR.count && sortedHR[hrIndex].startDate < windowEnd {
                lastHR = sortedHR[hrIndex]
                hrIndex += 1
            }
            while sdnnIndex < sortedSDNN.count && sortedSDNN[sdnnIndex].startDate < windowEnd {
                lastSDNN = sortedSDNN[sdnnIndex]
                sdnnIndex += 1
            }
            let localDay = localDate(current)
            let label = latestLabelByDate[localDay]
            let featuresAsOf = windowEnd
            rows.append(StudyCSV.row([
                current.studyISOString,
                String(windowMinutes),
                lastHR.map { String($0.quantity.doubleValue(for: HKUnit.count().unitDivided(by: .minute()))) } ?? "",
                lastHR.map { String(max(0, current.timeIntervalSince($0.startDate) / 60)) } ?? "",
                lastSDNN.map { String($0.quantity.doubleValue(for: .secondUnit(with: .milli))) } ?? "",
                lastSDNN.map { String(max(0, current.timeIntervalSince($0.startDate) / 60)) } ?? "",
                String(sum(energySamples, start: current, end: windowEnd, unit: .kilocalorie())),
                String(sum(stepSamples, start: current, end: windowEnd, unit: .count())),
                isSleep(sleepSamples, start: current, end: windowEnd) ? "1" : "0",
                sleepStage(sleepSamples, start: current, end: windowEnd),
                overlaps(workouts, start: current, end: windowEnd) ? "1" : "0",
                String(circadian(current).sin),
                String(circadian(current).cos),
                String(count(sortedHR, start: current.addingTimeInterval(-86400), end: current)),
                String(count(sortedSDNN, start: current.addingTimeInterval(-86400), end: current)),
                String(sleepMinutes(sleepSamples, start: current.addingTimeInterval(-86400), end: current)),
                quality(lastHR: lastHR, lastSDNN: lastSDNN, current: current),
                windowEnd.studyISOString,
                localDay,
                featuresAsOf.studyISOString,
                participantID,
                overlaps(blocks, start: current, end: windowEnd) ? "0" : "1",
                "feature_windows_v1",
                label?.labelTimestamp.studyISOString ?? ""
            ]))
            current = windowEnd
        }
        return rows
    }

    private static func floor(date: Date, windowMinutes: Int) -> Date {
        let calendar = Calendar.current
        let components = calendar.dateComponents([.year, .month, .day, .hour, .minute], from: date)
        let minute = ((components.minute ?? 0) / windowMinutes) * windowMinutes
        return calendar.date(from: DateComponents(
            timeZone: calendar.timeZone,
            year: components.year,
            month: components.month,
            day: components.day,
            hour: components.hour,
            minute: minute
        )) ?? date
    }

    private static func ceil(date: Date, windowMinutes: Int) -> Date {
        let floored = floor(date: date, windowMinutes: windowMinutes)
        if floored == date {
            return floored.addingTimeInterval(TimeInterval(windowMinutes * 60))
        }
        return floored.addingTimeInterval(TimeInterval(windowMinutes * 60))
    }

    private static func sum(_ samples: [HKQuantitySample], start: Date, end: Date, unit: HKUnit) -> Double {
        samples.filter { $0.startDate >= start && $0.startDate < end }
            .reduce(0) { $0 + $1.quantity.doubleValue(for: unit) }
    }

    private static func count(_ samples: [HKQuantitySample], start: Date, end: Date) -> Int {
        samples.filter { $0.startDate >= start && $0.startDate < end }.count
    }

    private static func isSleep(_ samples: [HKCategorySample], start: Date, end: Date) -> Bool {
        samples.contains { sample in
            HealthKitStudyExporter.normalizedSleepValue(sample.value).hasPrefix("asleep")
            && sample.startDate < end && sample.endDate > start
        }
    }

    private static func sleepStage(_ samples: [HKCategorySample], start: Date, end: Date) -> String {
        samples.first { $0.startDate < end && $0.endDate > start }
            .map { HealthKitStudyExporter.normalizedSleepValue($0.value) } ?? ""
    }

    private static func sleepMinutes(_ samples: [HKCategorySample], start: Date, end: Date) -> Double {
        samples.reduce(0) { total, sample in
            guard HealthKitStudyExporter.normalizedSleepValue(sample.value).hasPrefix("asleep") else { return total }
            return total + overlapMinutes(start, end, sample.startDate, sample.endDate)
        }
    }

    private static func overlaps(_ blocks: [CalibrationBlock], start: Date, end: Date) -> Bool {
        blocks.contains { block in
            guard let actualStart = block.actualStart, let actualEnd = block.actualEnd else { return false }
            return actualStart < end && actualEnd > start
        }
    }

    private static func overlaps(_ workouts: [HKWorkout], start: Date, end: Date) -> Bool {
        workouts.contains { workout in
            workout.startDate < end && workout.endDate > start
        }
    }

    private static func overlapMinutes(_ aStart: Date, _ aEnd: Date, _ bStart: Date, _ bEnd: Date) -> Double {
        max(0, min(aEnd, bEnd).timeIntervalSince(max(aStart, bStart)) / 60)
    }

    private static func circadian(_ date: Date) -> (sin: Double, cos: Double) {
        let components = Calendar.current.dateComponents([.hour, .minute], from: date)
        let minuteOfDay = Double((components.hour ?? 0) * 60 + (components.minute ?? 0))
        let angle = 2 * Double.pi * minuteOfDay / 1440
        return (Foundation.sin(angle), Foundation.cos(angle))
    }

    private static func quality(lastHR: HKQuantitySample?, lastSDNN: HKQuantitySample?, current: Date) -> String {
        guard let lastHR, let lastSDNN else { return "insufficient" }
        let hrDT = current.timeIntervalSince(lastHR.startDate) / 60
        let sdnnDT = current.timeIntervalSince(lastSDNN.startDate) / 60
        if hrDT > 180 || sdnnDT > 1440 { return "insufficient" }
        if hrDT > 30 || sdnnDT > 360 { return "limited" }
        return "good"
    }

    private static func latestLabelByDate(_ labels: [ReadinessLabel]) -> [String: ReadinessLabel] {
        var latest: [String: ReadinessLabel] = [:]
        for label in labels.sorted(by: labelSort) {
            latest[label.date] = label
        }
        return latest
    }

    private static func labelSort(_ lhs: ReadinessLabel, _ rhs: ReadinessLabel) -> Bool {
        if lhs.labelTimestamp != rhs.labelTimestamp {
            return lhs.labelTimestamp < rhs.labelTimestamp
        }
        if lhs.updatedAt != rhs.updatedAt {
            return lhs.updatedAt < rhs.updatedAt
        }
        return lhs.id.uuidString < rhs.id.uuidString
    }

    private static func localDate(_ date: Date) -> String {
        let formatter = DateFormatter()
        formatter.dateFormat = "yyyy-MM-dd"
        formatter.calendar = Calendar.current
        formatter.timeZone = TimeZone.current
        return formatter.string(from: date)
    }
}

private extension JSONEncoder {
    static let studyEncoder: JSONEncoder = {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        return encoder
    }()
}

private extension HKQuantityType {
    var defaultUnit: HKUnit {
        switch identifier {
        case HKQuantityTypeIdentifier.respiratoryRate.rawValue:
            return HKUnit.count().unitDivided(by: .minute())
        default:
            return .count()
        }
    }
}

private extension Date {
    var studyLocalISOString: String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.calendar = Calendar(identifier: .gregorian)
        formatter.timeZone = TimeZone.current
        formatter.dateFormat = "yyyy-MM-dd'T'HH:mm:ss.SSSXXXXX"
        return formatter.string(from: self)
    }
}
