import Foundation

// MARK: - 一次打坐

/// 字段名与服务器接收端严格对齐。session_id 固定等于 start_time，用来去重。
struct Session: Codable, Identifiable, Equatable {
    var start: Date
    var end: Date
    var durationSec: Int
    var hrAvg: Int?
    var hrMin: Int?
    var hrMax: Int?
    var sdnnMs: Double?
    /// 只有真的读到手表给的 RMSSD 才有值；读不到就是 nil（JSON 发 null）
    var rmssdMs: Double?
    var dataQuality: Int
    var sdnnSource: String
    var qualityNote: String
    /// 这一次窗口里到底有几条 SDNN 样本 —— 0 就是没有，别的地方不许补
    var sdnnSamples: Int
    var sourceDevice: String?
    /// 这次是否成功存进了体能训练（正念）
    var savedAsWorkout: Bool = false

    var id: String { Fmt.isoLocal(start) }
    var payload: SubmitPayload {
        SubmitPayload(session_id: id,
                      start_time: Fmt.isoLocal(start),
                      end_time: Fmt.isoLocal(end),
                      duration_sec: durationSec,
                      hr_avg: hrAvg, hr_min: hrMin, hr_max: hrMax,
                      sdnn_ms: sdnnMs, rmssd_ms: rmssdMs,
                      data_quality: dataQuality,
                      sdnn_source: sdnnSource,
                      sdnn_samples: sdnnSamples,
                      source_device: sourceDevice)
    }

    var durationText: String {
        let m = durationSec / 60, s = durationSec % 60
        return s == 0 ? "\(m) 分" : "\(m) 分 \(s) 秒"
    }
    var sdnnText: String? { sdnnMs.map { String(format: "%.1f ms", $0) } }
    var hrText: String { hrAvg.map { "\($0) bpm" } ?? "没拿到" }
}

// MARK: - 发给服务器的 JSON

struct SubmitPayload: Codable {
    var session_id: String
    var start_time: String
    var end_time: String
    var duration_sec: Int
    var hr_avg: Int?
    var hr_min: Int?
    var hr_max: Int?
    var sdnn_ms: Double?
    var rmssd_ms: Double?
    var data_quality: Int
    /// 这个 SDNN 是哪来的：手表实测 / 无
    var sdnn_source: String
    var sdnn_samples: Int
    var source_device: String?

    // JSONEncoder 默认会把 nil 字段**整个省略**。约定是「有什么发什么」，
    // 但 Muse 那边要能区分「这次没采到」和「字段压根没发」——
    // 所以缺值一律显式写成 null，不省略。
    private enum K: String, CodingKey {
        case session_id, start_time, end_time, duration_sec
        case hr_avg, hr_min, hr_max, sdnn_ms, rmssd_ms
        case data_quality, sdnn_source, sdnn_samples, source_device
    }

    func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: K.self)
        try c.encode(session_id, forKey: .session_id)
        try c.encode(start_time, forKey: .start_time)
        try c.encode(end_time, forKey: .end_time)
        try c.encode(duration_sec, forKey: .duration_sec)
        // 显式 null
        if let v = hr_avg { try c.encode(v, forKey: .hr_avg) } else { try c.encodeNil(forKey: .hr_avg) }
        if let v = hr_min { try c.encode(v, forKey: .hr_min) } else { try c.encodeNil(forKey: .hr_min) }
        if let v = hr_max { try c.encode(v, forKey: .hr_max) } else { try c.encodeNil(forKey: .hr_max) }
        if let v = sdnn_ms { try c.encode(v, forKey: .sdnn_ms) } else { try c.encodeNil(forKey: .sdnn_ms) }
        // 这条最关键：RMSSD 读不到就是 null，绝不省略、绝不写 0
        if let v = rmssd_ms { try c.encode(v, forKey: .rmssd_ms) } else { try c.encodeNil(forKey: .rmssd_ms) }
        try c.encode(data_quality, forKey: .data_quality)
        try c.encode(sdnn_source, forKey: .sdnn_source)
        try c.encode(sdnn_samples, forKey: .sdnn_samples)
        if let v = source_device { try c.encode(v, forKey: .source_device) } else { try c.encodeNil(forKey: .source_device) }
    }
}

// MARK: - 资格判定（数据质量 1~5）

/// 只回答「这一次的数可信吗」，不改数值。
///   5 打坐时段（±10 分钟窗口）里有手表实测的 SDNN
///   3 只有心率，SDNN 没采到
///   1 几乎没有数据
/// 绝不为凑「有数」而回退到别的时间段 —— 那会让趋势变成假的。
enum Quality {
    static func score(sdnnSamples: Int, hrSamples: Int, gapSec: Int) -> (Int, String) {
        if sdnnSamples >= 1 && gapSec < 900 { return (5, "手表在打坐前后测到了 SDNN") }
        if sdnnSamples >= 1 { return (4, "SDNN 距结束 \(gapSec / 60) 分钟，覆盖不全") }
        if hrSamples >= 3 { return (3, "只有心率，手表这段时间没测 SDNN") }
        return (1, "几乎没有数据")
    }
}