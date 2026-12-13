import AppIntents
import Foundation

// MARK: - 给快捷指令用的动作

/// AppIntent 自 watchOS 9 起可用，所以这些动作会自动出现在
/// **手表上的「快捷指令」App** 里，抬手就能调用，不需要碰手机。
///
/// 用法（在手表快捷指令里建一条）：
///   1. 「开始静坐」（本 App 提供）
///   2. 「设置专注模式 → 打坐 → 打开」
/// 把这条挂到表盘或快捷指令里，一键：专注开了 + 计时开始。
///
/// 说明：iOS/watchOS 不允许第三方 App 直接开关专注模式，
/// 所以「开专注」那一步必须由快捷指令那条来做，App 只提供「开始」动作。
struct MeditationStartIntent: AppIntent {
    static var title: LocalizedStringResource { "开始静坐" }
    static var description: IntentDescription {
        IntentDescription("开始一次静坐计时。配合快捷指令里的「设置专注模式」，可以一键进入免打扰。")
    }
    static var openAppWhenRun: Bool { true }

    @Parameter(title: "时长（分钟）", default: 10, inclusiveRange: (1, 240))
    var minutes: Int

    static var parameterSummary: some ParameterSummary {
        Summary("开始静坐 \(\.$minutes) 分钟")
    }

    @MainActor
    func perform() async throws -> some IntentResult & ProvidesDialog {
        let timer = SessionTimer.shared
        if timer.isRunning {
            return .result(dialog: "已经在静坐了。")
        }
        Handle.targetMinutes = minutes
        await timer.start(targetMinutes: minutes)
        return .result(dialog: "开始，\(minutes) 分钟。")
    }
}

// MARK: - 结束

struct MeditationStopIntent: AppIntent {
    static var title: LocalizedStringResource { "结束静坐" }
    static var description: IntentDescription {
        IntentDescription("结束当前静坐，保存记录并上传。")
    }
    static var openAppWhenRun: Bool { true }

    @MainActor
    func perform() async throws -> some IntentResult & ProvidesDialog {
        let timer = SessionTimer.shared
        guard timer.isRunning else { return .result(dialog: "现在没有在静坐。") }
        let s = await timer.finish()
        Store.shared.saveLocally(s.payload)
        _ = await Uploader.shared.flush()
        return .result(dialog: "记下了：\(s.durationText)。")
    }
}

// MARK: - 注册成 App 快捷指令

/// 只把 App 拉到开始页，不自动开始计时（配合快捷指令「先开专注，再进 App」）
struct MeditationOpenIntent: AppIntent {
    static var title: LocalizedStringResource { "打开静坐" }
    static var description: IntentDescription {
        IntentDescription("打开静坐 App 的开始页。配合快捷指令里的「设置专注模式」，可以做成抬手一点就进入免打扰的入口。")
    }
    static var openAppWhenRun: Bool { true }

    @MainActor
    func perform() async throws -> some IntentResult {
        // 不启动计时：用户还要在手表/手机上自己按开始
        if SessionTimer.shared.isRunning == false {
            NotificationCenter.default.post(name: .medOpenSetup, object: nil)
        }
        return .result()
    }
}

extension Notification.Name {
    static let medOpenSetup = Notification.Name("med.openSetup")
}

struct MeditationShortcuts: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        AppShortcut(intent: MeditationStartIntent(),
                    phrases: ["用\(.applicationName)开始静坐", "\(.applicationName)开始静坐"],
                    shortTitle: "开始静坐",
                    systemImageName: "figure.mind.and.body")
        AppShortcut(intent: MeditationOpenIntent(),
                    phrases: ["用\(.applicationName)打开静坐", "\(.applicationName)打开静坐"],
                    shortTitle: "打开静坐",
                    systemImageName: "figure.mind.and.body")
        AppShortcut(intent: MeditationStopIntent(),
                    phrases: ["用\(.applicationName)结束静坐", "\(.applicationName)结束静坐"],
                    shortTitle: "结束静坐",
                    systemImageName: "stop.circle")
    }
}