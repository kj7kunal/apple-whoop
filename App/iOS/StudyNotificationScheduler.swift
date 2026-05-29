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
        for dayOffset in 0..<14 {
            schedulePrompt(dayOffset: dayOffset, hour: 8, minute: 0, title: "Morning readiness", body: "Log your readiness and optionally start a rest calibration.")
            schedulePrompt(dayOffset: dayOffset, hour: 14, minute: 0, title: "Daytime calibration", body: "Optional normal-life calibration block. Start only if convenient.")
            schedulePrompt(dayOffset: dayOffset, hour: 21, minute: 0, title: "Evening check-in", body: "Log your day and optionally start an evening rest calibration.")
        }
    }

    private func schedulePrompt(dayOffset: Int, hour: Int, minute: Int, title: String, body: String) {
        let calendar = Calendar.current
        guard let base = calendar.date(byAdding: .day, value: dayOffset, to: Date()) else { return }
        var components = calendar.dateComponents([.year, .month, .day], from: base)
        components.hour = hour
        components.minute = minute

        let content = UNMutableNotificationContent()
        content.title = title
        content.body = body
        content.sound = .default

        let trigger = UNCalendarNotificationTrigger(dateMatching: components, repeats: false)
        let request = UNNotificationRequest(identifier: "study-\(dayOffset)-\(hour)-\(minute)", content: content, trigger: trigger)
        UNUserNotificationCenter.current().add(request)
    }
}
