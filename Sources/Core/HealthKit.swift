import Foundation
import HealthKit

// MARK: - 读什么

/// 读 Apple Watch 自己算好、已落盘的样本：
///   - 心率（HeartRate）：打坐时手表在静息状态下本来就会采
///   - 心率变异性 SDNN：手表在静息时算一次，落一条
/// **不做的事**：不拿心率值反推 RMSSD / LF/HF。没有 RR 间隔就算不出来，
/// 硬凑出来的数会让 HF 和 rMSSD 被压到极小、LF/HF 被撑得极大。
enum Health {
    static let store = HKHealthStore()

    static let hrType = HKQuantityType.quantityType(forIdentifier: .heartRate)!
    static let sdnnType = HKQuantityType.quantityType(forIdentifier: .heartRateVariabilitySDNN)!

    /// RMSSD 的量纲标识符：用字符串而不是枚举，避免新 SDK 抬高部署目标。
    /// 读不到就是 nil，**永远不自己算**。
    static let rmssdIdentifier = "HKQuantityTypeIdentifierHeartRateVariabilityRMSSD"
    static var rmssdType: HKQuantityType? {
        HKQuantityType.quantityType(forIdentifier: HKQuantityTypeIdentifier(rawValue: rmssdIdentifier))
    }

    static var isAvailable: Bool { HKHealthStore.isHealthDataAvailable() }

    /// SDNN 取数窗口：打坐时段 ±10 分钟。
    /// 理由：SDNN 不是连续采的，手表静息时才落一条，打坐 11 分钟里可能一条都没有。
    /// 取前后 10 分钟能让「这一次」有机会拿到真数；拿不到就是 0 条，不许拿别的时间段顶替。
    static let sdnnWindowBefore: TimeInterval = 600
    static let sdnnWindowAfter: TimeInterval = 600

    // MARK: 授权

    /// 读权限 + **写权限**（写运动，因为打坐要存成一条「正念」体能训练）。
    /// 只申请读的话，`healthStore.save(workout)` 会因无权限直接抛错，
    /// 表现就是「健康里看不到这次打坐」。
    static func requestAuthorization() async -> Bool {
        var read: Set<HKObjectType> = [hrType, sdnnType]
        if let r = rmssdType { read.insert(r) }
        let share: Set<HKSampleType> = [HKObjectType.workoutType()]
        do {
            try await store.requestAuthorization(toShare: share, read: read)
            return true
        } catch {
            NSLog("Meditation health auth failed: \(error)")
            return false
        }
    }

    /// 查「结束时刻附近」有没有一条正念训练 —— 用来判断 save 是真失败还是只是报了错。
    static func hasWorkout(around end: Date, activityType: HKWorkoutActivityType) async -> Bool {
        let from = end.addingTimeInterval(-15 * 60)
        let to = end.addingTimeInterval(15 * 60)
        let pred = HKQuery.predicateForSamples(withStart: from, end: to, options: [])
        let sort = NSSortDescriptor(key: HKSampleSortIdentifierEndDate, ascending: false)
        let found: [HKWorkout] = await withCheckedContinuation { (c: CheckedContinuation<[HKWorkout], Never>) in
            let q = HKSampleQuery(sampleType: HKObjectType.workoutType(), predicate: pred,
                                  limit: 5, sortDescriptors: [sort]) { _, list, _ in
                c.resume(returning: (list as? [HKWorkout]) ?? [])
            }
            store.execute(q)
        }
        return found.contains { $0.workoutActivityType == activityType }
    }

    /// 静坐这条训练往哪儿存
    static func workoutWriteAllowed() -> Bool {
        store.authorizationStatus(for: HKObjectType.workoutType()) == .sharingAuthorized
    }

    // MARK: 样本查询

    struct Values {
        var hrAvg: Int?
        var hrMin: Int?
        var hrMax: Int?
        var hrSamples = 0
        var sdnnMs: Double?
        var sdnnSamples = 0
        var latestSdnnAt: Date?
        var rmssdMs: Double?
    }

    fileprivate static func query(_ type: HKSampleType, _ from: Date, _ to: Date) async -> [HKQuantitySample] {
        let pred = HKQuery.predicateForSamples(withStart: from, end: to, options: [])
        let sort = NSSortDescriptor(key: HKSampleSortIdentifierStartDate, ascending: true)
        return await withCheckedContinuation { (cont: CheckedContinuation<[HKQuantitySample], Never>) in
            let q = HKSampleQuery(sampleType: type, predicate: pred, limit: HKObjectQueryNoLimit,
                                  sortDescriptors: [sort]) { _, list, _ in
                cont.resume(returning: (list as? [HKQuantitySample]) ?? [])
            }
            store.execute(q)
        }
    }

    /// 取一次打坐的值。SDNN 窗口是打坐时段 ±10 分钟。
    /// 心率只取打坐时段本身（前后那 10 分钟不算「这一次的心率」）。
    static func collect(from start: Date, to end: Date) async -> Values {
        var v = Values()
        let bpm = HKUnit.count().unitDivided(by: .minute())
        let ms = HKUnit.secondUnit(with: .milli)

        let hrVals = await query(hrType, start, end).map { $0.quantity.doubleValue(for: bpm) }
            .filter { $0 > 20 && $0 < 220 }
        if !hrVals.isEmpty {
            v.hrSamples = hrVals.count
            v.hrAvg = Int((hrVals.reduce(0, +) / Double(hrVals.count)).rounded())
            v.hrMin = Int(hrVals.min()!.rounded())
            v.hrMax = Int(hrVals.max()!.rounded())
        }

        let wFrom = start.addingTimeInterval(-sdnnWindowBefore)
        let wTo = end.addingTimeInterval(sdnnWindowAfter)
        let sdnn = await query(sdnnType, wFrom, wTo)
        if !sdnn.isEmpty {
            v.sdnnSamples = sdnn.count
            // 取离打坐中点最近的那条，最贴近「这一次」的静息状态
            let mid = start.addingTimeInterval(end.timeIntervalSince(start) / 2)
            let best = sdnn.min { abs($0.startDate.timeIntervalSince(mid)) < abs($1.startDate.timeIntervalSince(mid)) }
            v.sdnnMs = best?.quantity.doubleValue(for: ms)
            v.latestSdnnAt = best?.startDate
        }

        if let rt = rmssdType {
            let rs = await query(rt, wFrom, wTo)
            if let last = rs.last { v.rmssdMs = last.quantity.doubleValue(for: ms) }
        }
        return v
    }

    /// 自检用：某类样本在窗口里有多少条
    static func countSamples(_ type: HKSampleType, from: Date, to: Date) async -> Int {
        await query(type, from, to).count
    }

    /// 最近一条 SDNN（只在自检页展示，**绝不塞进打坐记录**）
    static func latestSdnn(_ days: Int = 7) async -> (Date, Double)? {
        let to = Date(), from = to.addingTimeInterval(-Double(days) * 86400)
        guard let last = await query(sdnnType, from, to).last else { return nil }
        return (last.startDate, last.quantity.doubleValue(for: HKUnit.secondUnit(with: .milli)))
    }
}