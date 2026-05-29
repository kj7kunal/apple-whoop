import Combine
import Foundation
import UserNotifications

@MainActor
final class StudyNotificationScheduler: ObservableObject {
    @Published private(set) var authorizationStatus: UNAuthorizationStatus = .notDetermined

    func refreshAuthorizationStatus() async {
        let settings = await UNUserNotificationCenter.current().notificationSettings()
        authorizationStatus = settings.authorizationStatus
    }

    func requestAuthorization() async {
        do {
            _ = try await UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound])
            await refreshAuthorizationStatus()
        } catch {
            print("Notification authorization error: \(error)")
        }
    }

    func scheduleDefaultStudyPrompts(starting startDate: Date = Date()) async {
        await requestAuthorization()
        guard authorizationStatus == .authorized || authorizationStatus == .provisional else { return }

        UNUserNotificationCenter.current().removeAllPendingNotificationRequests()
        let calendar = Calendar.current
        let studyStart = calendar.startOfDay(for: startDate)
        let now = Date()
        for dayOffset in 0..<14 {
            schedulePrompt(studyStart: studyStart, dayOffset: dayOffset, hour: 8, minute: 0, now: now, title: "Morning readiness", body: "Log your readiness and optionally start a rest calibration.")
            schedulePrompt(studyStart: studyStart, dayOffset: dayOffset, hour: 14, minute: 0, now: now, title: "Daytime calibration", body: "Optional normal-life calibration block. Start only if convenient.")
            schedulePrompt(studyStart: studyStart, dayOffset: dayOffset, hour: 21, minute: 0, now: now, title: "Evening check-in", body: "Log your day and optionally start an evening rest calibration.")
        }
    }

    private func schedulePrompt(studyStart: Date, dayOffset: Int, hour: Int, minute: Int, now: Date, title: String, body: String) {
        let calendar = Calendar.current
        guard let base = calendar.date(byAdding: .day, value: dayOffset, to: studyStart) else { return }
        var components = calendar.dateComponents([.year, .month, .day], from: base)
        components.hour = hour
        components.minute = minute
        components.second = 0
        guard let triggerDate = calendar.date(from: components), triggerDate > now else { return }

        let content = UNMutableNotificationContent()
        content.title = title
        content.body = body
        content.sound = .default

        let triggerComponents = calendar.dateComponents([.year, .month, .day, .hour, .minute], from: triggerDate)
        let trigger = UNCalendarNotificationTrigger(dateMatching: triggerComponents, repeats: false)
        let request = UNNotificationRequest(identifier: "study-\(dayOffset)-\(hour)-\(minute)", content: content, trigger: trigger)
        UNUserNotificationCenter.current().add(request)
    }
}
