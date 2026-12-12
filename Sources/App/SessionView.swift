import SwiftUI

// MARK: - 手机端界面

/// 手机端的全部内容：一个大按钮 + 本次结果 + 历史 + 自检。
/// 按钮的意义有两层：
///   1) 抬手就能开打坐（手表上也能开）
///   2) 点下去的瞬间告诉服务器「现在开始」，你的快捷指令自动化靠这个信号开集中模式
struct RootView: View {
    @EnvironmentObject var app: AppState
    @State private var showSelfCheck = false

    var body: some View {
        NavigationStack {
            VStack(spacing: 24) {
                Spacer()
                switch app.phase {
                case .idle: idleArea
                case .running, .paused: runningArea
                case .done: doneArea
                }
                Spacer()
                if let t = app.toast {
                    Text(t).font(.footnote).foregroundStyle(.secondary)
                }
            }
            .padding(24)
            .navigationTitle("打坐")
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    NavigationLink { HistoryView() } label: { Image(systemName: "list.bullet") }
                }
            }
        }
    }

    private var idleArea: some View {
        VStack(spacing: 16) {
            Text("坐下之前先喝口水").font(.subheadline).foregroundStyle(.secondary)
            Button {
                Task { await app.start(preCountdown: 0) }
            } label: {
                ZStack {
                    Circle().fill(.green.opacity(0.15)).frame(width: 200, height: 200)
                    Circle().stroke(.green, lineWidth: 2).frame(width: 170, height: 170)
                    Text("开始").font(.title2.weight(.medium)).foregroundStyle(.green)
                }
            }
            .buttonStyle(.plain)
            if !app.healthAllowed {
                Text("健康数据还没授权，打坐记录会缺心率")
                    .font(.caption).foregroundStyle(.orange)
            }
        }
    }

    private var runningArea: some View {
        VStack(spacing: 20) {
            TimelineView(.periodic(from: .now, by: 1)) { _ in
                Text(Fmt.clock(app.timer.elapsed))
                    .font(.system(size: 64, weight: .thin, design: .rounded))
                    .monospacedDigit()
            }
            Text(app.phase == .paused ? "已暂停" : "停止的那一刻才会读数据")
                .font(.footnote).foregroundStyle(.secondary)
            HStack(spacing: 16) {
                Button(app.phase == .paused ? "继续" : "暂停") {
                    if app.phase == .paused { app.resume() } else { app.pause() }
                }
                .buttonStyle(.bordered).tint(.gray)
                Button("结束") { Task { await app.finish() } }
                    .buttonStyle(.borderedProminent).tint(.indigo)
            }
        }
    }

    private var doneArea: some View {
        VStack(spacing: 12) {
            if let r = app.result {
                Text("这次 \(r.durationText)").font(.title3.weight(.medium))
                row("心率", r.hrText)
                row("SDNN", r.sdnnSamples > 0 ? (r.sdnnText ?? "-") : "没采到")
                row("质量", "\(r.dataQuality)/5")
                Text(r.qualityNote).font(.caption).foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
            }
            Button("完成") { app.reset() }.buttonStyle(.bordered)
        }
    }

    private func row(_ k: String, _ v: String) -> some View {
        HStack {
            Text(k).foregroundStyle(.secondary)
            Spacer()
            Text(v)
        }
        .font(.subheadline)
        .frame(maxWidth: 240)
    }
}