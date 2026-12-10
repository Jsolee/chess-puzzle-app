import SwiftUI
import UserNotifications

/// One quiet notice a day, only if you ask for it and only on days you haven't trained yet.
@MainActor enum Reminder {
    private static let key = "reminderMinutes"
    private static let ids = (0..<7).map { "daily-\($0)" }
    /// Minutes after midnight, or nil when off.
    static var minutes: Int? { UserDefaults.standard.object(forKey: key) as? Int }

    /// False when notifications are denied in the phone's settings.
    @discardableResult
    static func turnOn(at minutes: Int = 21 * 60) async -> Bool {
        guard (try? await UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound])) == true else { return false }
        UserDefaults.standard.set(minutes, forKey: key)
        schedule()
        return true
    }

    /// Allowed once and later switched off in the phone's settings.
    static var denied: Bool {
        get async { await UNUserNotificationCenter.current().notificationSettings().authorizationStatus == .denied }
    }

    static func turnOff() {
        UserDefaults.standard.removeObject(forKey: key)
        UNUserNotificationCenter.current().removePendingNotificationRequests(withIdentifiers: ids)
    }

    /// The next week's notices, rewritten each time the app is left so today's is dropped once you've trained.
    static func schedule(now: Date = Date()) {
        let center = UNUserNotificationCenter.current()
        center.removePendingNotificationRequests(withIdentifiers: ids)
        guard let minutes else { return }
        let ready = Progress.shared.waiting > 0
        let stone = (Progress.shared.gifts.first?.mineral ?? Cutting.offer(Progress.shared.held).first).map(Subject.rough)
        for offset in 0..<ids.count {
            if offset == 0 && Progress.shared.trainedToday { continue }
            guard let day = Calendar.current.date(byAdding: .day, value: offset, to: now),
                  let at = Calendar.current.date(bySettingHour: minutes / 60, minute: minutes % 60, second: 0, of: day), at > now else { continue }
            let content = UNMutableNotificationContent()
            if let stone {
                content.title = ready ? String(localized: "Tens una pedra per tallar") : stone.title
                content.body = ready ? String(localized: "A dins hi ha una peça nova.") : String(localized: "Un puzzle i s'omple una mica més.")
                if let picture = picture(stone, id: offset) { content.attachments = [picture] }
            } else {
                content.title = String(localized: "El puzzle d'avui")
                content.body = String(localized: "T'espera al tauler.")
            }
            content.sound = .default
            let when = Calendar.current.dateComponents([.year, .month, .day, .hour, .minute], from: at)
            center.add(UNNotificationRequest(identifier: ids[offset], content: content, trigger: UNCalendarNotificationTrigger(dateMatching: when, repeats: false)))
        }
    }

    /// The stone itself, shown beside the words. The system takes the file, so each notice gets its own copy.
    private static func picture(_ stone: Subject, id: Int) -> UNNotificationAttachment? {
        guard let source = Bundle.main.url(forResource: "\(stone.art)-00", withExtension: "webp"),
              let data = UIImage(contentsOfFile: source.path)?.pngData() else { return nil }
        let url = URL.temporaryDirectory.appending(path: "reminder-\(id).png")
        try? data.write(to: url)
        return try? UNNotificationAttachment(identifier: "gem", url: url)
    }
}
