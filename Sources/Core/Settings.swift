import Foundation

// MARK: - 用户设置（记在手表上）

/// 这些都必须记住，不然每次都要重调（用户明确要求）：
///   - 上一次用的目标时长
///   - 提前提醒开没开
enum Handle {
    private static let d = UserDefaults.standard

    private enum Key {
        static let target = "med.targetMinutes"
        static let nearEnd = "med.nearEndEnabled"
        static let initialized = "med.initialized"
    }

    /// 默认 10 分钟；之后沿用上一次
    static var targetMinutes: Int {
        get {
            let v = d.integer(forKey: Key.target)
            return v > 0 ? v : 10
        }
        set {
            d.set(max(1, min(240, newValue)), forKey: Key.target)
            d.set(true, forKey: Key.initialized)
        }
    }

    /// 临近结束（还剩 1 分钟）震一下，默认开
    static var nearEndEnabled: Bool {
        get {
            if d.object(forKey: Key.nearEnd) == nil { return true }
            return d.bool(forKey: Key.nearEnd)
        }
        set { d.set(newValue, forKey: Key.nearEnd) }
    }

    /// 快捷档：常用时长，点一下就选
    static let presets = [10, 15, 20, 30]
}