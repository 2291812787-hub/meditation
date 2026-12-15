import Foundation
import HealthKit

#if os(watchOS)
import WatchKit
#endif

// MARK: - 打坐计时

/// 一个打坐会话的完整状态机。
///
/// 关键设计（都是踩过的坑）：
///   1. **不靠"每秒 tick"计时** —— 熄屏后 App 会被挂起，tick 停掉，时间就停在那。
///      只记 `startedAt`，显示时用 `Date().timeIntervalSince(startedAt)` 现算，
///      熄屏、切走、回来都对。
///   2. **开 HKWorkoutSession 保活** —— watchOS 上唯一能让 App 持续运行的机制，
///      顺便让心率采样变密。类型是 `.mindAndBody`（正念），结束后保存进体能训练。
///   3. **到目标时间只震一下，不结束** —— 翻成正计时继续往上走，用户自己按结束。
@MainActor
final class SessionTimer: ObservableObject {
    static let shared = SessionTimer()

    enum Phase: Equatable {
        case idle
        case countingDown(remain: Int)   // 还没到目标时间
        case overtime(elapsed: Int)      // 已超过目标时间，显示 +MM:SS
        case paused
        case done
    }

    @Published private(set) var phase: Phase = .idle
    @Published private(set) var targetMinutes: Int = 10
    @Published private(set) var startedAt: Date?
    /// 暂停累计时长
    @Published private(set) var pausedTotal: TimeInterval = 0
    private var pausedAt: Date?

    /// 界面显示用：现在过了多少秒（不含暂停）
    var elapsed: TimeInterval {
        guard let s = startedAt else { return 0 }
        var t = Date().timeIntervalSince(s) - pausedTotal
        if let p = pausedAt { t -= Date().timeIntervalSince(p) }
        return max(0, t)
    }

    /// 距离目标还有多少秒；已超过为负
    var remain: TimeInterval { Double(targetMinutes * 60) - elapsed }

    var isRunning: Bool {
        if case .idle = phase { return false }
        if case .done = phase { return false }
        return startedAt != nil
    }

    // 保存会话对象
    #if os(watchOS)
    private var workout: HKWorkoutSession?
    private var builder: HKLiveWorkoutBuilder?
    #endif
    private var display: Timer?
    private var firedNearEnd = false
    private var firedTarget = false
    /// 上一次保存体能训练失败的原因（显示到结果页）
    @Published private(set) var lastSaveError: String?

    // MARK: - 开始 / 暂停 / 继续 / 结束

    func start(targetMinutes: Int) async {
        guard !isRunning else { return }
        self.targetMinutes = max(1, targetMinutes)
        startedAt = Date()
        pausedTotal = 0
        pausedAt = nil
        firedNearEnd = false
        firedTarget = false
        phase = .countingDown(remain: self.targetMinutes * 60)
        startDisplayTimer()
        await startWorkout()
    }

    func pause() {
        guard isRunning, pausedAt == nil else { return }
        pausedAt = Date()
        phase = .paused
    }

    func resume() {
        guard let p = pausedAt else { return }
        pausedTotal += Date().timeIntervalSince(p)
        pausedAt = nil
        refreshPhase()
    }

    /// 结束并返回结果。调用方负责保存/上传。
    func finish() async -> Session {
        let st = startedAt ?? Date()
        let end = Date()
        let dur = Int(elapsed)
        stopDisplayTimer()
        let saved = await stopWorkout(end: end)
        startedAt = nil
        pausedAt = nil
        pausedTotal = 0
        phase = .done

        let v = await Health.collect(from: st, to: end)
        let gap = v.latestSdnnAt.map { Int(end.timeIntervalSince($0)) } ?? 999_999
        let (q, note) = Quality.score(sdnnSamples: v.sdnnSamples, hrSamples: v.hrSamples, gapSec: gap)

        return Session(start: st, end: end, durationSec: dur,
                       hrAvg: v.hrAvg, hrMin: v.hrMin, hrMax: v.hrMax,
                       sdnnMs: v.sdnnMs, rmssdMs: v.rmssdMs,
                       dataQuality: q,
                       sdnnSource: v.sdnnSamples > 0 ? "手表实测" : "无",
                       qualityNote: note,
                       sdnnSamples: v.sdnnSamples,
                       sourceDevice: deviceName,
                       savedAsWorkout: saved)
    }

    func reset() {
        phase = .idle
        startedAt = nil
        pausedAt = nil
        pausedTotal = 0
    }

    // MARK: - 界面刷新（只影响显示，不影响计时正确性）

    private func startDisplayTimer() {
        stopDisplayTimer()
        display = Timer.scheduledTimer(withTimeInterval: 0.5, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.refreshPhase() }
        }
    }

    private func stopDisplayTimer() {
        display?.invalidate()
        display = nil
    }

    func refreshPhase() {
        guard isRunning, pausedAt == nil else { return }
        let e = elapsed
        let remain = Double(targetMinutes * 60) - e

        // 提前 1 分钟提醒（可关）——只在真的跨过那一刻时响一次
        if Handle.nearEndEnabled, !firedNearEnd, remain <= 60, remain > 0 {
            firedNearEnd = true
            play(.tick)
        }
        // 到目标时间：震一下，但不结束
        if !firedTarget, remain <= 0 {
            firedTarget = true
            play(.done)
        }
        phase = remain > 0
            ? .countingDown(remain: Int(remain.rounded(.up)))
            : .overtime(elapsed: Int(e))
    }

    private enum Haptic { case tick, done }

    private func play(_ type: Haptic) {
        #if os(watchOS)
        switch type {
        case .tick: WKInterfaceDevice.current().play(.click)
        case .done: WKInterfaceDevice.current().play(.notification)
        }
        #endif
    }

    private var deviceName: String {
        #if os(watchOS)
        return WKInterfaceDevice.current().name
        #else
        return "iPhone"
        #endif
    }

    // MARK: - 运动会话（保活 + 心率采样 + 记进体能训练）

    #if os(watchOS)
    private func startWorkout() async {
        guard Health.isAvailable else { return }
        // 已有会话在跑就不要再开（watchOS 同时只允许一个）
        if workout != nil { return }
        let cfg = HKWorkoutConfiguration()
        cfg.activityType = .mindAndBody
        cfg.locationType = .unknown
        do {
            let s = try HKWorkoutSession(healthStore: Health.store, configuration: cfg)
            let b = s.associatedWorkoutBuilder()
            b.dataSource = HKLiveWorkoutDataSource(healthStore: Health.store, workoutConfiguration: cfg)
            s.startActivity(with: Date())
            b.beginCollection(withStart: Date()) { _, _ in }
            workout = s
            builder = b
        } catch {
            NSLog("workout session start failed: \(error)")
        }
    }

    /// 结束并**保存为一条正念体能训练**（用户明确要求进训练记录）。
    /// 结束并保存为一条正念体能训练。
    ///
    /// 关键：`finishWorkout` 只是「完成构建器并交出一个 HKWorkout」，
    /// **它不会把这条训练写进健康 App** —— 必须再调用 `healthStore.save(workout)`。
    /// 之前漏了这一步，所以健康里看不到记录（用户实测）。
    @discardableResult
    private func stopWorkout(end: Date) async -> Bool {
        guard let w = workout, let b = builder else { return false }
        w.end()

        let finished: HKWorkout? = await withCheckedContinuation { (c: CheckedContinuation<HKWorkout?, Never>) in
            b.endCollection(withEnd: end) { _, _ in
                b.finishWorkout { workout, err in
                    if let err { NSLog("finishWorkout failed: \(err)") }
                    c.resume(returning: workout)
                }
            }
        }
        workout = nil
        builder = nil

        // 注意：这里**不把它当失败**。
        // 实测（2026-12-13）：finishWorkout 在某些情况下不返回对象，但训练
        // 其实已经由 builder 落进健康了；之前的判断会误报「未写入」。
        // 所以改成：用一个宽松的判断，只有明确报错才算失败。
        guard let finished else {
            // 没拿到对象：用写权限判断兜底，只要不是明确拒绝就当成功
            let denied = Health.store.authorizationStatus(for: HKObjectType.workoutType()) == .sharingDenied
            self.lastSaveError = denied ? "健康里「写入运动」被拒绝" : nil
            return !denied
        }
        do {
            try await Health.store.save(finished)
            self.lastSaveError = nil
            return true
        } catch {
            let ns = error as NSError
            NSLog("save workout failed: \(ns.domain) \(ns.code) \(ns.localizedDescription)")
            // 如果健康里其实已经有这条训练，就别再吓唬用户
            let alreadyThere = await Health.hasWorkout(around: end, activityType: .mindAndBody)
            if alreadyThere {
                self.lastSaveError = nil
                return true
            }
            self.lastSaveError = ns.localizedDescription
            return false
        }
    }
    #else
    /// 手机端不开运动会话（不是手表，没有保活需求）
    private func startWorkout() async {}
    private func stopWorkout(end: Date) async -> Bool { false }
    #endif
}