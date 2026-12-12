import SwiftUI
import UserNotifications
#if canImport(UIKit)
import UIKit
#endif

// MARK: - 打坐期间通知不响

/// 这一层不是「开关集中模式」（iOS 不给第三方 App 这个权限），
/// 而是把「本 App 自己的通知」在打坐期间全掐掉 + 撤掉已排程的通知。
/// 真正的全系统免打扰要靠「快捷指令自动化」——它需要手机解锁，
/// 这条限制我在 STATUS.md 里写清楚，不粉饰。
final class SilentCenter: NSObject, UNUserNotificationCenterDelegate {
    static let shared = SilentCenter()
    private let key = "med.silentRange"
    private var cached: (Date, Date)?

    private override init() { super.init() }

    func install() {
        if cached == nil { load() }
        UNUserNotificationCenter.current().delegate = self
    }

    private func load() {
        let d = UserDefaults.standard
        if let a = d.object(forKey: key + ".a") as? Date, let b = d.object(forKey: key + ".b") as? Date {
            cached = (a, b)
        }
    }

    func begin() {
        cached = (Date(), Date().addingTimeInterval(6 * 3600))
        save()
        UNUserNotificationCenter.current().removeAllPendingNotificationRequests()
        UNUserNotificationCenter.current().removeAllDeliveredNotifications()
    }

    func end() {
        cached = nil
        save()
    }

    private func save() {
        let d = UserDefaults.standard
        d.set(cached?.0, forKey: key + ".a")
        d.set(cached?.1, forKey: key + ".b")
    }

    var isSilenced: Bool {
        if cached == nil { load() }
        guard let c = cached else { return false }
        return Date() >= c.0 && Date() <= c.1
    }

    func userNotificationCenter(_ center: UNUserNotificationCenter,
                                willPresent notification: UNNotification,
                                withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void) {
        completionHandler(isSilenced ? [] : [.banner, .sound])
    }

    func userNotificationCenter(_ center: UNUserNotificationCenter,
                                didReceive response: UNNotificationResponse,
                                withCompletionHandler completionHandler: @escaping () -> Void) {
        completionHandler()
    }
}