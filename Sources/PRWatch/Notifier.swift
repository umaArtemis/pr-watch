import Foundation
import UserNotifications

@MainActor
final class Notifier {
    enum Availability: Equatable {
        case unknown
        case ready
        case unavailable
    }

    private(set) var availability: Availability = .unknown

    func requestAuthorization() async {
        guard availability == .unknown else { return }
        guard Bundle.main.bundleIdentifier != nil else {
            availability = .unavailable
            return
        }
        do {
            let granted = try await UNUserNotificationCenter.current()
                .requestAuthorization(options: [.alert, .sound])
            availability = granted ? .ready : .unavailable
        } catch {
            availability = .unavailable
        }
    }

    func post(title: String, body: String, identifier: String) async {
        guard availability == .ready else { return }
        let content = UNMutableNotificationContent()
        content.title = title
        content.body = body
        content.sound = .default
        let request = UNNotificationRequest(identifier: identifier, content: content, trigger: nil)
        try? await UNUserNotificationCenter.current().add(request)
    }
}
