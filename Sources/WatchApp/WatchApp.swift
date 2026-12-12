import SwiftUI
import WatchKit

// MARK: - 手表端（真正干活的地方）

/// 手表上完成整套流程：预倒计时 → 震动 → 正计时 → 暂停/继续 → 停止。
/// 数据**先落手表本地**，然后手表自己直连服务器（蜂窝/WiFi 都行），
/// 所以打坐不需要手机参与。发不出去就排队，下次打开或下次结束时补发。
@main
struct MeditationWatchApp: App {
    @StateObject private var vm = WatchVM()
    var body: some Scene {
        WindowGroup {
            WatchRoot().environmentObject(vm)
        }
    }
}

@MainActor
final class WatchVM: ObservableObject {
    enum Phase { case idle, counting, running, paused, done }
    @Published var phase: Phase = .idle
    @Published var result: Session?
    @Published var preCountdown: Int = 0   // 选中的预倒计时分钟
    @Published var healthOK = false
    @Published var uploaded = false
    let timer = SessionTimer.shared
    private var poller: Task<Void, Never>?

    func boot() async {
        if Health.isAvailable { healthOK = await Health.requestAuthorization() }
        // 一进 App 先把队列里欠的补发掉
        Task { await Uploader.shared.flush() }
    }

    func start() async {
        phase = .counting
        await timer.begin(preCountdown: preCountdown * 60)
        // 只是为了让界面跟着倒计时走
        poller = Task {
            while !Task.isCancelled {
                try? await Task.sleep(nanoseconds: 300_000_000)
                if timer.inCountdown { self.phase = .counting }
                else if timer.isRunning { self.phase = timer.isPaused ? .paused : .running; break }
                else { break }
            }
        }
    }

    func togglePause() {
        if timer.isPaused { timer.resume(); phase = .running }
        else { timer.pause(); phase = .paused }
    }

    func stop() async {
        poller?.cancel()
        let s = await timer.finish()
        // 1) 先落盘 —— 这是最硬的保证
        Store.shared.saveLocally(s.payload)
        // 2) 再试着直连发（手表自己的网络，不经手机）
        WKInterfaceDevice.current().play(.success)
        result = s
        phase = .done
        if await Uploader.hasNetwork() {
            let r = await Uploader.shared.flush()
            uploaded = Store.shared.queue.isEmpty
            NSLog("med flush: \(r.joined(separator: " / "))")
        } else {
            uploaded = false
        }
    }

    func reset() { phase = .idle; result = nil; uploaded = false; timer.objectWillChange.send() }
}

struct WatchRoot: View {
    @EnvironmentObject var vm: WatchVM

    var body: some View {
        Group {
            switch vm.phase {
            case .idle:
                ScrollView {
                    VStack(spacing: 8) {
                        Text("打坐").font(.headline)
                        HStack(spacing: 4) {
                            ForEach([0, 1, 3, 5], id: \.self) { m in
                                Button(m == 0 ? "无" : "\(m)分") { vm.preCountdown = m }
                                    .font(.caption2)
                                    .tint(vm.preCountdown == m ? .green : .gray)
                            }
                        }
                        Button { Task { await vm.start() } } label: {
                            Text("开始").frame(maxWidth: .infinity)
                        }
                        .buttonStyle(.borderedProminent).tint(.green)
                        .disabled(!vm.healthOK)
                        if !vm.healthOK {
                            Text("需要在手表上允许读健康数据").font(.caption2).foregroundStyle(.orange)
                        }
                    }
                }
                .task { await vm.boot() }

            case .counting, .running, .paused:
                VStack(spacing: 6) {
                    TimelineView(.periodic(from: .now, by: 1)) { _ in
                        Text(vm.phase == .counting
                             ? Fmt.clock(Double(vm.timer.countdownLeft))
                             : Fmt.clock(vm.timer.elapsed))
                            .font(.system(size: 42, weight: .thin, design: .rounded))
                            .monospacedDigit()
                            .foregroundStyle(vm.phase == .counting ? .orange : .primary)
                    }
                    Text(vm.phase == .counting ? "准备" : (vm.phase == .paused ? "已暂停" : "保持安静"))
                        .font(.caption2).foregroundStyle(.secondary)
                    HStack {
                        if vm.phase != .counting {
                            Button { vm.togglePause() } label: {
                                Text(vm.phase == .paused ? "继续" : "暂停")
                            }.tint(.gray)
                        }
                        Button { Task { await vm.stop() } } label: { Text("结束") }.tint(.indigo)
                    }
                }

            case .done:
                ScrollView {
                    VStack(spacing: 4) {
                        Text("完成").font(.headline)
                        if let r = vm.result {
                            Text(r.durationText).font(.caption)
                            Text("心率 \(r.hrText)").font(.caption2)
                            Text(r.sdnnSamples > 0 ? "SDNN \(r.sdnnText ?? "-")" : "这次没采到 SDNN")
                                .font(.caption2)
                                .foregroundStyle(r.sdnnSamples > 0 ? .primary : .secondary)
                            Text(vm.uploaded ? "已上传" : "已存本机，下次补发")
                                .font(.caption2)
                                .foregroundStyle(vm.uploaded ? .green : .orange)
                        }
                        Button { vm.reset() } label: { Text("好") }
                    }
                }
            }
        }
    }
}