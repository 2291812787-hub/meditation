import SwiftUI
import WatchKit

// MARK: - 手表端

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
    enum Screen { case setup, running, result }

    @Published var screen: Screen = .setup
    @Published var targetMinutes: Int = Handle.targetMinutes
    @Published var nearEndEnabled: Bool = Handle.nearEndEnabled
    @Published var result: Session?
    @Published var healthReady = false
    @Published var uploadState: String = ""
    @Published var uploadOK = false

    let timer = SessionTimer.shared
    private var poller: Task<Void, Never>?

    // MARK: 启动

    func boot() async {
        targetMinutes = Handle.targetMinutes
        // 熄屏后视图被销毁，抬腕回来时如果会话还在跑，要直接回到运行界面
        if timer.isRunning {
            screen = .running
            return
        }
        nearEndEnabled = Handle.nearEndEnabled
        if Health.isAvailable {
            healthReady = await Health.requestAuthorization()
        }
        // 进 App 先把欠的补发掉（手表自己发，不经手机）
        Task {
            let r = await Uploader.shared.flush()
            if !r.isEmpty { NSLog("med boot flush: \(r.joined(separator: " | "))") }
        }
    }

    // MARK: 时长选择（表冠滚轮 + 快捷档，记住上一次）

    func setTarget(_ m: Int) {
        targetMinutes = max(1, min(240, m))
        Handle.targetMinutes = targetMinutes
    }

    func setNearEnd(_ on: Bool) {
        nearEndEnabled = on
        Handle.nearEndEnabled = on
    }

    // MARK: 开始 / 暂停 / 结束

    func start() async {
        Handle.targetMinutes = targetMinutes
        screen = .running
        uploadState = ""
        await timer.start(targetMinutes: targetMinutes)
        // 只用来驱动界面刷新，计时本身不依赖它（熄屏也不影响）
        poller = Task {
            while !Task.isCancelled {
                try? await Task.sleep(nanoseconds: 500_000_000)
                if !timer.isRunning { break }
            }
        }
    }

    func togglePause() {
        if timer.phase == .paused { timer.resume() } else { timer.pause() }
    }

    func stop() async {
        poller?.cancel()
        let s = await timer.finish()
        Store.shared.saveLocally(s.payload)
        result = s
        screen = .result

        // 手表自己直连上传（不经过手机）
        uploadState = "上传中…"
        let r = await Uploader.shared.flush()
        uploadOK = Store.shared.queue.isEmpty
        uploadState = uploadOK ? "已上传" : (r.first ?? "已存本机，稍后补发")
        NSLog("med upload: \(r.joined(separator: " | "))")
    }

    func reset() {
        timer.reset()
        result = nil
        screen = .setup
        uploadState = ""
        uploadOK = false
    }
}

// MARK: - 界面

struct WatchRoot: View {
    @EnvironmentObject var vm: WatchVM
    @State private var showFocusHelp = false

    var body: some View {
        Group {
            switch vm.screen {
            case .setup: setup
            case .running: running
            case .result: resultView
            }
        }
        .task { if vm.screen == .setup { await vm.boot() } }
        .sheet(isPresented: $showFocusHelp) { FocusHelpView() }
    }

    // ---- 设置：选时长 ----

    private var setup: some View {
        ScrollView {
            VStack(spacing: 6) {
                Text("静坐").font(.headline)

                // 时长：滚轮自由选
                HStack(spacing: 2) {
                    Picker("时长", selection: Binding(
                        get: { vm.targetMinutes },
                        set: { vm.setTarget($0) }
                    )) {
                        ForEach(1...120, id: \.self) { m in
                            Text("\(m) 分").tag(m)
                        }
                    }
                    .pickerStyle(.wheel)
                    .frame(height: 62)
                }

                // 快捷档
                HStack(spacing: 4) {
                    ForEach(Handle.presets, id: \.self) { m in
                        Button("\(m)") { vm.setTarget(m) }
                            .font(.caption2)
                            .tint(vm.targetMinutes == m ? .green : .gray)
                    }
                }

                Toggle("临近提醒", isOn: Binding(
                    get: { vm.nearEndEnabled },
                    set: { vm.setNearEnd($0) }
                ))
                .font(.caption2)

                Button {
                    Task { await vm.start() }
                } label: {
                    Text("开始").frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent)
                .tint(.green)
                .disabled(!vm.healthReady)

                if !vm.healthReady {
                    Text("正在请求健康权限…").font(.caption2).foregroundStyle(.orange)
                }

                Button("免打扰怎么设") { showFocusHelp = true }
                    .font(.caption2)
            }
            .padding(.horizontal, 6)
        }
    }

    // ---- 运行：倒计时 → 正计时，两个阶段都能暂停/结束 ----

    private var running: some View {
        TimelineView(.periodic(from: .now, by: 0.5)) { _ in
            VStack(spacing: 4) {
                Text(clockText)
                    .font(.system(size: 44, weight: .thin, design: .rounded))
                    .monospacedDigit()
                    .minimumScaleFactor(0.6)
                    .foregroundStyle(vm.timer.phase.showsOvertime ? Color.green : Color.primary)

                Text(caption)
                    .font(.caption2)
                    .foregroundStyle(.secondary)

                HStack(spacing: 8) {
                    Button {
                        vm.togglePause()
                    } label: {
                        Text(vm.timer.phase == .paused ? "继续" : "暂停")
                    }
                    .tint(.gray)

                    Button {
                        Task { await vm.stop() }
                    } label: {
                        Text("结束")
                    }
                    .tint(.indigo)
                }
            }
        }
    }

    private var clockText: String {
        let e = Int(vm.timer.elapsed)
        let target = vm.timer.targetMinutes * 60
        switch vm.timer.phase {
        case .countingDown(let r):
            return mmss(r)
        case .overtime(let el):
            let over = el - target
            return over > 0 ? "+" + mmss(over) : mmss(target - el)
        case .paused:
            // 暂停时按当前已走时间显示：没到目标显示剩余，超过目标显示 +MM:SS
            let over = e - target
            return over > 0 ? "+" + mmss(over) : mmss(target - e)
        case .idle, .done:
            return mmss(e)
        }
    }

    private var caption: String {
        switch vm.timer.phase {
        case .countingDown: return "目标 \(vm.timer.targetMinutes) 分钟"
        case .overtime: return "已到 \(vm.timer.targetMinutes) 分，还在继续"
        case .paused: return "已暂停"
        case .idle, .done: return ""
        }
    }

    private func mmss(_ s: Int) -> String {
        String(format: "%02d:%02d", max(0, s) / 60, max(0, s) % 60)
    }

    // ---- 结果 ----

    private var resultView: some View {
        ScrollView {
            VStack(spacing: 3) {
                Text("完成").font(.headline)
                if let r = vm.result {
                    Text(r.durationText).font(.caption)
                    Text("心率 \(r.hrText)").font(.caption2)
                    Text(r.sdnnSamples > 0 ? "SDNN \(r.sdnnText ?? "-")" : "这次没采到 SDNN")
                        .font(.caption2)
                        .foregroundStyle(r.sdnnSamples > 0 ? .primary : .secondary)
                    Text(r.savedAsWorkout ? "已记入体能训练" : "未写入体能训练")
                        .font(.caption2)
                        .foregroundStyle(r.savedAsWorkout ? .green : .orange)
                    if !r.savedAsWorkout, let e = vm.timer.lastSaveError {
                        Text(e).font(.caption2).foregroundStyle(.orange)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
                Text(vm.uploadState)
                    .font(.caption2)
                    .foregroundStyle(vm.uploadOK ? .green : .orange)
                Button("好") { vm.reset() }
            }
            .padding(.horizontal, 4)
        }
    }
}

extension SessionTimer.Phase {
    /// 只判断「是不是已经过了目标时间」，不读主线程上的实时属性 —— 否则会编译报
    /// "main actor-isolated property can not be referenced from a nonisolated context"。
    var showsOvertime: Bool {
        switch self {
        case .overtime: return true
        case .paused:   return false
        default:        return false
        }
    }
}

// MARK: - 免打扰说明

/// iOS/watchOS 不允许第三方 App 直接开关专注模式。
/// 唯一的路是「快捷指令」，所以这里必须把步骤写清楚，而不是假装 App 能自己做到。
struct FocusHelpView: View {
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 6) {
                Text("让打坐时安静").font(.headline)
                Text("系统不允许 App 自己开关专注，所以要在「快捷指令」里建一条，一键同时做两件事：")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                step("1", "打开手表上的「快捷指令」App")
                step("2", "新建快捷指令，添加操作「开始静坐」")
                step("3", "再添加「设置专注模式」→ 选「打坐」→ 打开")
                step("4", "保存，把它放到表盘上")
                Text("之后抬手点一下，专注开了、计时也开始。结束时手动关专注（iOS 不许自动关）。")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }
            .padding(.horizontal, 4)
        }
    }

    private func step(_ n: String, _ t: String) -> some View {
        HStack(alignment: .top, spacing: 4) {
            Text(n).font(.caption2.bold()).foregroundStyle(.green)
            Text(t).font(.caption2)
        }
    }
}
