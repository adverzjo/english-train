import Foundation
import Observation
import UserNotifications

/// Gestisce la notifica della parola del giorno e le sue azioni rapide.
@MainActor
@Observable
final class NotificationManager: NSObject, UNUserNotificationCenterDelegate {
    static let shared = NotificationManager()

    static let categoryID = "WORD_OF_DAY"
    private static let idPrefix = "wotd-"

    enum Action: String {
        case open, listen = "LISTEN", known = "KNOWN", practice = "PRACTICE"
    }

    struct PendingAction: Equatable, Identifiable {
        let id = UUID()
        let action: Action
        let term: String
    }

    /// L'ultima azione arrivata da una notifica, gestita da RootView.
    var pendingAction: PendingAction?

    func configure() {
        let center = UNUserNotificationCenter.current()
        center.delegate = self
        let listen = UNNotificationAction(identifier: Action.listen.rawValue, title: "Ascolta la pronuncia",
                                          options: [.foreground], icon: UNNotificationActionIcon(systemImageName: "speaker.wave.2"))
        let known = UNNotificationAction(identifier: Action.known.rawValue, title: "La conosco già",
                                         options: [], icon: UNNotificationActionIcon(systemImageName: "checkmark"))
        let practice = UNNotificationAction(identifier: Action.practice.rawValue, title: "Esercitati ora",
                                            options: [.foreground], icon: UNNotificationActionIcon(systemImageName: "pencil"))
        let category = UNNotificationCategory(identifier: Self.categoryID, actions: [listen, known, practice],
                                              intentIdentifiers: [], options: [])
        center.setNotificationCategories([category])
    }

    func requestAuthorization() async -> Bool {
        do {
            return try await UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound, .badge])
        } catch {
            return false
        }
    }

    /// iOS tiene al massimo 64 notifiche locali: programmiamo 14 giorni e rinnoviamo a ogni apertura.
    func scheduleWordOfDay(words: [Word], hour: Int, minute: Int) async {
        let center = UNUserNotificationCenter.current()
        let pending = await center.pendingNotificationRequests()
        let old = pending.map(\.identifier).filter { $0.hasPrefix(Self.idPrefix) }
        center.removePendingNotificationRequests(withIdentifiers: old)

        let calendar = Calendar.current
        let today = calendar.startOfDay(for: .now)
        for (offset, word) in words.prefix(14).enumerated() {
            guard let day = calendar.date(byAdding: .day, value: offset, to: today) else { continue }
            var components = calendar.dateComponents([.year, .month, .day], from: day)
            components.hour = hour
            components.minute = minute
            if let fireDate = calendar.date(from: components), fireDate <= .now { continue }

            let content = UNMutableNotificationContent()
            content.title = "Parola del giorno: \(word.term)"
            content.subtitle = word.meaning
            content.body = "“\(word.example)” · Tieni premuto per le opzioni"
            content.categoryIdentifier = Self.categoryID
            content.userInfo = ["term": word.term]
            content.sound = .default

            let trigger = UNCalendarNotificationTrigger(dateMatching: components, repeats: false)
            let request = UNNotificationRequest(identifier: "\(Self.idPrefix)\(offset)-\(word.term)",
                                                content: content, trigger: trigger)
            try? await center.add(request)
        }
    }

    // MARK: UNUserNotificationCenterDelegate

    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter,
                                            willPresent notification: UNNotification) async -> UNNotificationPresentationOptions {
        [.banner, .sound]
    }

    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter,
                                            didReceive response: UNNotificationResponse) async {
        let term = response.notification.request.content.userInfo["term"] as? String ?? ""
        let identifier = response.actionIdentifier
        await MainActor.run {
            let action = Action(rawValue: identifier) ?? .open
            NotificationManager.shared.pendingAction = PendingAction(action: action, term: term)
        }
    }
}
