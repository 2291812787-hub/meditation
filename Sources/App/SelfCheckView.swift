import SwiftUI

// MARK: - 自检

/// 这一版最怕的不是崩溃，是「数据看起来正常但其实是假的」。
/// 两页用本机真实数据跑：
///   1. 这一段到底有没有手表的 SDNN 样本
///   2. 发出去的 JSON 服务器回了什么、队列里卡在哪
struct SelfCheckView: View {
    @StateObject private var tester = Tester()

    var body: some View {
        List {
            Section {
                page(title: "健康数据", lines: tester.health) { Task { await tester.runHealth() } }
            }
            Section {
                page(title: "发送链路", lines: tester.net) { Task { await tester.runNet() } }
            }
            Section {
                Text("任何一条 ✗ 都要先修，不能靠「看起来正常」过关。")
                    .font(.caption2).foregroundStyle(.secondary)
            }
        }
        .navigationTitle("自检")
        .task {
            await tester.runHealth()
            await tester.runNet()
        }
        .tint(Theme.ink)
    }

    @ViewBuilder
    private func page(title: String, lines: [Tester.Line], run: @escaping () -> Void) -> some View {
        VStack(alignment: .leading, spacing: 7) {
            Text(title).font(.caption.bold()).foregroundStyle(Theme.ink)
            if lines.isEmpty { Text("跑一下").font(.caption2).foregroundStyle(.secondary) }
            ForEach(lines) { l in
                HStack(alignment: .top, spacing: 6) {
                    Text(l.ok ? "✓" : "✗").font(.caption.bold())
                        .foregroundStyle(l.ok ? Theme.ok : Theme.warn)
                    Text(l.text).font(.caption2)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            Button("重跑", action: run).font(.caption2).padding(.top, 6)
        }
        .padding(.vertical, 4)
    }
}

@MainActor
final class Tester: ObservableObject {
    struct Line: Identifiable {
        let id = UUID(); let ok: Bool; let text: String
    }
    @Published var health: [Line] = []
    @Published var net: [Line] = []

    func runHealth() async {
        var out: [Line] = []
        out.append(Line(ok: Health.isAvailable, text: "HealthKit 可用"))
        if let (d, v) = await Health.latestSdnn(30) {
            out.append(Line(ok: true, text: String(format: "最近 SDNN：%@ %.1f ms（距今 %.0f 小时）",
                                                    Fmt.short(d), v, -d.timeIntervalSinceNow / 3600)))
        } else {
            out.append(Line(ok: false, text: "最近 30 天没有 SDNN 样本——检查「健康→心率变异性」是否给了权限，以及表戴够时间没有"))
        }
        if let rm = Health.rmssdType {
            let to = Date(), from = to.addingTimeInterval(-7 * 86400)
            let got = await Health.countSamples(rm, from: from, to: to)
            out.append(Line(ok: got > 0, text: "RMSSD 类型存在，近 7 天样本 \(got) 条"))
        } else {
            out.append(Line(ok: true, text: "RMSSD 类型不存在 → 按 null 发，符合约定"))
        }
        if let p = Store.shared.allSessions.first,
           let st = Fmt.date(from: p.start_time), let en = Fmt.date(from: p.end_time) {
            let v = await Health.collect(from: st, to: en)
            out.append(Line(ok: v.sdnnSamples > 0,
                            text: "最近这次（\(Fmt.short(st))）窗口查询：SDNN 样本 \(v.sdnnSamples) 条，心率样本 \(v.hrSamples) 条"
                                + (v.sdnnMs.map { String(format: "，SDNN %.1f", $0) } ?? "")))
        }
        health = out
    }

    func runNet() async {
        var out: [Line] = []
        // 先把口令状态打出来：401 到底是「没配口令」还是「口令不对」
        let tok = Config.token
        out.append(Line(ok: !tok.isEmpty,
                        text: tok.isEmpty
                            ? "本机没有口令（构建时没注入）→ 必然是 401"
                            : "口令已注入（\(tok.count) 字符）"))
        let p = SubmitPayload(session_id: "SELFTEST-\(Int(Date().timeIntervalSince1970))",
                              start_time: Fmt.isoLocal(Date().addingTimeInterval(-60)),
                              end_time: Fmt.isoLocal(Date()),
                              duration_sec: 60, hr_avg: 70, hr_min: 66, hr_max: 74,
                              sdnn_ms: nil, rmssd_ms: nil, data_quality: 1,
                              sdnn_source: "自检", sdnn_samples: 0, source_device: "SelfCheck")
        do {
            let r = try await Uploader.shared.probe(p)
            out.append(Line(ok: true, text: "POST 200 → \(r)"))
        } catch let e as SubmitError {
            out.append(Line(ok: false, text: "POST 失败（\(e.permanent ? "不可重试" : "可重试")）：\(e.message)"))
        } catch {
            out.append(Line(ok: false, text: "POST 抛错：\(error)"))
        }
        let q = Store.shared.queue
        out.append(Line(ok: q.filter { $0.deliveredAt == nil }.isEmpty,
                        text: "队列 \(q.filter { $0.deliveredAt == nil }.count) 条待发 / 已发 \(Store.shared.delivered.count) 条"))
        for e in q.prefix(5) {
            out.append(Line(ok: false, text: "\(Fmt.short(Fmt.date(from: e.payload.start_time) ?? Date())) 试 \(e.attempts) 次：\(e.lastError ?? "—")"))
        }
        net = out
    }
}