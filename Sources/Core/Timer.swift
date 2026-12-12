import Foundation
import HealthKit

#if os(watchOS)
import WatchKit
#endif

// MARK: - 打坐计时

/// 打坐期间的计时。**不开 HKWorkoutSession** —— 用户明确否了，理由也成立：
/// 开运动只会让心率采样变密，不会多出 SDNN（SDNN 是手表自己在静息时算的，
/// 跟有没有运动会话无关），反而会往训练记录里塞一条假的「体能训练」。
///
/// 流程：可选预倒计时（到点震一下）→ 正计时 → 暂停只冻结计时（数据采集不中断）→ 停止。
@MainActor
final class SessionTimer: ObservableObject {
    static let shared = SessionTimer()

    @Published private(set) var start: Date?
    @Published private(set) var paused: TimeInterval = 0
    @Published private(set) var isPaused = false
    /// 预倒计时：>0 时表示还在「准备」阶段，正计时尚未开始
    @Published private(set) var countdownLeft: Int = 0

    private var pauseAt: Date?
    private var ticker: Timer?
    private var countdownTick: Timer?

    var isRunning: Bool { start != nil }
    var inCountdown: Bool { countdownLeft > 0 }

    var elapsed: TimeInterval {
        guard let s = start else { return 0 }
        var t = Date().timeIntervalSince(s) - paused
        if let p = pauseAt { t -= Date().timeIntervalSince(p) }
        return max(0, t)
    }

    // MARK: 开始

    func begin(preCountdown: Int = 0) async {
        guard start == nil else { return }
        paused = 0
        pauseAt = nil
        isPaused = false

        if preCountdown > 0 {
            countdownLeft = preCountdown
            countdownTick = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] _ in
                Task { @MainActor in
                    guard let self else { return }
                    self.countdownLeft -= 1
                    if self.countdownLeft <= 0 {
                        self.countdownTick?.invalidate(); self.countdownTick = nil
                        self.beginCountUp()
                    }
                }
            }
        } else {
            beginCountUp()
        }
    }

    private func beginCountUp() {
        start = Date()
        countdownLeft = 0
        #if os(watchOS)
        WKInterfaceDevice.current().play(.notification)
        #endif
        ticker = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.objectWillChange.send() }
        }
    }

    // MARK: 暂停 / 继续

    /// 只是冻结计时。**不碰 HealthKit**：没有运动会话，也就没有「暂停」的副作用。
    func pause() {
        guard isRunning, pauseAt == nil else { return }
        pauseAt = Date()
        isPaused = true
    }

    func resume() {
        guard let p = pauseAt else { return }
        paused += Date().timeIntervalSince(p)
        pauseAt = nil
        isPaused = false
    }

    // MARK: 结束

    func finish() async -> Session {
        let st = start ?? Date()
        let end = Date()
        let dur = Int(elapsed)
        ticker?.invalidate(); ticker = nil
        countdownTick?.invalidate(); countdownTick = nil
        start = nil; pauseAt = nil; paused = 0; isPaused = false; countdownLeft = 0

        let v = await Health.collect(from: st, to: end)
        let gap = v.latestSdnnAt.map { Int(end.timeIntervalSince($0)) } ?? 999_999
        let (q, note) = Quality.score(sdnnSamples: v.sdnnSamples, hrSamples: v.hrSamples, gapSec: gap)

        // 红线：没有真测的 SDNN 就是没有。**不拿最近一次冒充这一次**，
        // 也不拿心率反推。宁可 sdnn_ms 发 null，让 Muse 那边知道这次的缺席。
        return Session(start: st, end: end, durationSec: dur,
                       hrAvg: v.hrAvg, hrMin: v.hrMin, hrMax: v.hrMax,
                       sdnnMs: v.sdnnMs, rmssdMs: v.rmssdMs,
                       dataQuality: q, sdnnSource: v.sdnnSamples > 0 ? "手表实测" : "无",
                       qualityNote: note,
                       sdnnSamples: v.sdnnSamples,
                       sourceDevice: deviceName)
    }

    private var deviceName: String {
        #if os(watchOS)
        return WKInterfaceDevice.current().name
        #else
        return "iPhone"
        #endif
    }
}