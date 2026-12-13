import SwiftUI

// MARK: - 设置

/// 只留真正有用的：服务器备份状态、健康权限状态、自检入口。
struct SettingsView: View {
    @EnvironmentObject var app: AppState
    @State private var pending = 0
    @State private var lastSdnn = "还没查"
    @State private var log: [String] = []

    var body: some View {
        List {
            Section("服务器备份") {
                LabeledContent("地址", value: "47.102.104.164:8080")
                LabeledContent("待发", value: "\(pending) 条")
                Button("立刻重发") {
                    Task {
                        log = await Uploader.shared.flush() + log
                        refresh()
                    }
                }
                ForEach(log.prefix(6), id: \.self) { l in
                    Text(l).font(.caption2).foregroundStyle(.secondary)
                }
            }

            Section("健康数据") {
                Button("请求权限") {
                    Task { app.healthAllowed = await Health.requestAuthorization() }
                }
                LabeledContent("已授权", value: app.healthAllowed ? "是" : "否")
                Text(lastSdnn).font(.caption).foregroundStyle(.secondary)
            }

            Section("免打扰（快捷指令）") {
                NavigationLink("怎么建：一键开专注 + 开静坐") { FocusGuideView() }
                Text("建一条快捷指令，打开「打坐」专注 → 打开本 App。在快捷指令详情里打开「在 Apple Watch 上运行」，这条就会同步到手表，抬手点一下即可。")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }

            Section {
                NavigationLink("自检") { SelfCheckView() }
            }
        }
        .navigationTitle("设置")
        .task { refresh(); await loadSdnn() }
        .tint(Theme.ink)
    }

    private func refresh() {
        pending = Store.shared.queue.filter { $0.deliveredAt == nil }.count
    }

    private func loadSdnn() async {
        if let (d, v) = await Health.latestSdnn(7) {
            lastSdnn = String(format: "最近一条 SDNN：%@ %.1f ms", Fmt.short(d), v)
        } else {
            lastSdnn = "最近 7 天没有 SDNN 样本"
        }
    }
}