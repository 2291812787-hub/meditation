import SwiftUI

// MARK: - 免打扰快捷指令：手把手

/// 目标（用户明确要的效果）：
///   抬手点一下 → 打开「打坐」专注模式 → 跳到静坐的开始页
///
/// 必须走快捷指令的原因：iOS / watchOS 都不允许第三方 App 直接开关专注模式，
/// 没有 API。App 只能提供「开始静坐」这个动作，剩下的靠快捷指令串起来。
///
/// 关于「在手表上用」：Apple Watch 的快捷指令里**没有**「设置专注模式」这个操作，
/// 所以这条指令实际跑在 iPhone 上（手表只是遥控器）。手机在旁边时完全可用；
/// 手机彻底不在时，专注那一步不会发生。
struct FocusGuideView: View {
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        List {
            Section {
                Text("做完一次，以后抬手点一下就行。")
                    .font(.footnote)
            }

            Section("第一步：建一条快捷指令") {
                step("1", "打开「快捷指令」App → 底部「快捷指令」→ 右上角 ➕")
                step("2", "点「添加操作」→ 搜索「专注」→ 选「设置专注模式」→ 把模式改成「打坐」，状态选「打开」")
                step("3", "再点「添加操作」→ 搜索「静坐」→ 选「开始静坐」（这是本 App 提供的动作）→ 时长填你想要的值")
                step("4", "给这条指令起名：「开始打坐」→ 完成")
            }

            Section {
                step("5", "打开这条指令的详情（⋯→ 详情）→ 找到「在 Apple Watch 上运行」→ 打开")
                step("6", "回到手表：按数码表冠 → 找到「快捷指令」→「开始打坐」应该已经同步过来")
                step("7", "长按它 →「添加到表盘」，以后抬手点一下就好")
            } header: {
                Text("第二步：同步到手表")
            }

            Section {
                Text("「设置专注模式」这个操作只在 iPhone 上存在，手表上没有。所以手表点下去，实际是让手机把专注打开——**手机要在附近、别关机**。")
                    .font(.footnote)
                Text("如果手机上没看到「在 Apple Watch 上运行」这个开关，先确认已经在「Apple Watch」App 里装好了「静坐」。")
                    .font(.footnote).foregroundStyle(.secondary)
            } header: {
                Text("要知道的两件事")
            }
        }
        .navigationTitle("免打扰")
    }

    private func step(_ n: String, _ t: String) -> some View {
        HStack(alignment: .top, spacing: 10) {
            Text(n)
                .font(.caption.bold())
                .frame(width: 20, height: 20)
                .background(Theme.ink.opacity(0.12), in: Circle())
                .foregroundStyle(Theme.ink)
            Text(t).font(.callout).fixedSize(horizontal: false, vertical: true)
        }
    }
}