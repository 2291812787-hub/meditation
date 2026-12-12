import Foundation

#if canImport(UIKit)
import UIKit
#endif

// MARK: - 握手（免打扰的真正入口）

/// iOS 不开放「开关集中模式」。唯一的合法接口是「快捷指令」。
/// 但快捷指令在手机锁屏时**跑不起来** —— 这是关键前提，不能假装不存在。
///
/// 所以远端的触发器走「文件握手」，两条腿：
///   1. 手机在前台（App 打开着）：App 直接 GET 服务器 /med/focus?on=1
///   2. 手机在锁屏：App 把这次打坐的开始/结束时间**提前写进服务器的焦点日历**
///      你的「个人自动化 → 打开链接」不参与，改由一条每日自动化按日历开/关集中模式。
///
/// 一次打坐只写一条记录，服务器按时间窗口自动开/关，不依赖手机被解锁。
/// 实测不成立的部分我会如实标出来（见 STATUS.md），不装作能做到。
enum FocusSchedule {
    private static let queueKey = "med.handshake.pending"

    /// 预登记：把这次的开始/结束时间交给服务器排程
    static func schedule(start: Date, end: Date, countdownEnd: Date?) async -> Bool {
        struct Body: Codable {
            let start_time: String
            let end_time: String
            let countdown_end: String?
        }
        let b = Body(start_time: Fmt.isoLocal(start),
                     end_time: Fmt.isoLocal(end),
                     countdown_end: countdownEnd.map(Fmt.isoLocal))
        guard let data = try? JSONEncoder().encode(b) else { return false }
        var req = URLRequest(url: Config.focusScheduleURL)
        req.httpMethod = "POST"
        req.timeoutInterval = 10
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.setValue(Config.token, forHTTPHeaderField: "X-Meditation-Token")
        req.httpBody = data
        do {
            let (_, resp) = try await URLSession.shared.data(for: req)
            return (200...299).contains((resp as? HTTPURLResponse)?.statusCode ?? 0)
        } catch {
            NSLog("focus schedule failed: \(error)")
            return false
        }
    }

    static func enqueue(_ start: Date, _ end: Date) {
        var q = UserDefaults.standard.array(forKey: queueKey) as? [String] ?? []
        q.append("\(Fmt.isoLocal(start))|\(Fmt.isoLocal(end))")
        UserDefaults.standard.set(Array(q.suffix(20)), forKey: queueKey)
    }

    static func flushPending() async {
        let q = UserDefaults.standard.array(forKey: queueKey) as? [String] ?? []
        guard !q.isEmpty else { return }
        var left: [String] = []
        for item in q {
            let parts = item.split(separator: "|").map(String.init)
            guard parts.count == 2,
                  let s = Fmt.date(from: parts[0]), let e = Fmt.date(from: parts[1]) else { continue }
            // 已经结束的就别再登记了
            if e < Date() { continue }
            if !(await schedule(start: s, end: e, countdownEnd: nil)) { left.append(item) }
        }
        UserDefaults.standard.set(left, forKey: queueKey)
    }
}

// MARK: - 瞬间握手（App 在前台时）

/// App 在前台时，按钮按下立刻告诉服务器「现在开/关」，
/// 服务器写一个时间戳文件，快捷指令的「打开链接」自动化据此反应。
final class Handshake {
    private let on: Date?
    private let off: Date?

    init() {
        let d = UserDefaults.standard
        on = d.object(forKey: "med.hs.on") as? Date
        off = d.object(forKey: "med.hs.off") as? Date
    }

    func fire(on isOn: Bool) async {
        var req = URLRequest(url: isOn ? Config.focusOnURL : Config.focusOffURL)
        req.timeoutInterval = 8
        req.httpMethod = "GET"
        do {
            let (_, resp) = try await URLSession.shared.data(for: req)
            let code = (resp as? HTTPURLResponse)?.statusCode ?? 0
            if (200...299).contains(code) {
                UserDefaults.standard.set(Date(), forKey: isOn ? "med.hs.on" : "med.hs.off")
            } else {
                NSLog("focus signal HTTP \(code)")
            }
        } catch {
            NSLog("focus signal failed: \(error)")
        }
    }
}