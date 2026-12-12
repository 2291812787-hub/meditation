import AppIntents
import Foundation

// MARK: - 给快捷指令用的入口

/// AppIntent 自 watchOS 9 起可用，所以 App 里这个类型会自动出现在
/// **手表上的「快捷指令」App** 里。
///
/// 用法（在手表快捷指令里建一条）：
///   「开始打坐」→ 打开「打坐」专注模式
/// 把这条挂到表盘或放到快捷指令里，抬手一点：专注开了 + 计时开始，全程不碰手机。
///
/// 注意：App 自己**不能**直接开关专注模式（iOS 不给这个 API），
/// 所以「开专注」这一步必须由快捷指令那条来做，App 只提供「开始」这个动作。
struct MeditationStartIntent: AppIntent {
    static var title: LocalizedStringResource { "开始打坐" }
    static var description: IntentDescription {
        IntentDescription("开始一次打坐计时。配合快捷指令里的「设置专注模式」，可以一键进入免打扰。")
    }
    static var openAppWhenRun: Bool { true }

    @Parameter(title: "准备倒计时（分钟）", default: 0, inclusiveRange: (0, 60))
    var countdownMinutes: Int

    static var parameterSummary: some ParameterSummary {
        Summary("开始打坐，先准备 \(\.$countdownMinutes) 分钟")
    }

    @MainActor
    func perform() async throws -> some IntentResult & ProvidesDialog {
        // 计时统一由一个入口管，避免手表和手机各开一个
        let timer = SessionTimer.shared
        if !timer.isRunning {
            await timer.begin(preCountdown: countdownMinutes * 60)
        }
        return .result(dialog: "开始，\(countdownMinutes) 分钟后正式计时。")
    }
}

// MARK: - 结束

struct MeditationStopIntent: AppIntent {
    static var title: LocalizedStringResource { "结束打坐" }
    static var description: IntentDescription {
        IntentDescription("结束当前打坐，保存记录并尝试上传。")
    }
    static var openAppWhenRun: Bool { true }

    @MainActor
    func perform() async throws -> some IntentResult & ProvidesDialog {
        let timer = SessionTimer.shared
        guard timer.isRunning else { return .result(dialog: "现在没有在打坐。") }
        let s = await timer.finish()
        Store.shared.saveLocally(s.payload)
        _ = await Uploader.shared.flush()
        return .result(dialog: "记下了：\(s.durationText)。")
    }
}

// MARK: - 注册

struct MeditationShortcuts: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        AppShortcut(intent: MeditationStartIntent(),
                    phrases: ["用\(.applicationName)开始打坐", "\(.applicationName)开始打坐"],
                    shortTitle: "开始打坐",
                    systemImageName: "figure.mind.and.body")
        AppShortcut(intent: MeditationStopIntent(),
                    phrases: ["用\(.applicationName)结束打坐", "\(.applicationName)结束打坐"],
                    shortTitle: "结束打坐",
                    systemImageName: "stop.circle")
    }
}