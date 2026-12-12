import Foundation
import HealthKit
import SwiftUI
import UIKit

// MARK: - 入口（手机端不是壳）

/// 这个 App 不是「手表 + 一个空壳手机 App」。
/// 手机端有自己完整的界面：中间的大按钮同时负责
///   1) 握手：把「现在开打坐」写进服务器，你的快捷指令自动化据此开/关集中模式
///   2) 兜底：手表送不出去时，由手机补发
/// 原因：iOS 不允许第三方 App 直接开关集中模式，唯一可靠的接口是
/// 「快捷指令 + 个人自动化」。而手机被锁着的时候，只有 App 自己在前台
/// 才跑得起来 —— 所以按钮必须在手机上，抬手就能点。
@main
struct MeditationPhoneApp: App {
    @StateObject private var app = AppState.shared
    @Environment(\.scenePhase) private var phase

    var body: some Scene {
        WindowGroup {
            RootView()
                .environmentObject(app)
                .task { await app.boot() }
        }
        .onChange(of: phase) { _, new in
            if new == .active { Task { await app.onForeground() } }
        }
    }
}

// MARK: - 全局状态

@MainActor
final class AppState: ObservableObject {
    static let shared = AppState()

    @Published var healthAllowed = false
    @Published var phase: Phase = .idle
    @Published var result: Session?
    @Published var toast: String?
    @Published var history: [SubmitPayload] = []
    @Published var pending = 0

    enum Phase { case idle, running, paused, done }

    let timer = SessionTimer.shared
    private(set) var handshake: Handshake?

    private init() {}

    func boot() async {
        healthAllowed = await Health.requestAuthorization()
        SilentCenter.shared.install()
        handshake = Handshake()
        reloadHistory()
        await pushPending()
    }

    func onForeground() async {
        await pushPending()
        await FocusSchedule.flushPending()
    }

    // MARK: 记录与队列

    func reloadHistory() {
        history = Array(Store.shared.allSessions.prefix(60))
        pending = Store.shared.queue.filter { $0.deliveredAt == nil }.count
    }

    func pushPending() async {
        let lines = await Uploader.shared.flush()
        if !lines.isEmpty { toast = lines.first }
        reloadHistory()
    }

    // MARK: 按钮

    /// 开始。顺序很重要：先发信号（让别人别来打扰），再开始计时。
    func start(preCountdown: Int) async {
        guard phase == .idle else { return }
        phase = .running
        SilentCenter.shared.begin()
        await handshake?.fire(on: true)
        await timer.begin(preCountdown: preCountdown)

        // 预倒计时结束前不开始记正计时，但信号已经发了 —— 这正是要的：
        // 集中模式在坐下的那一刻就该生效。
        if preCountdown > 0 {
            for _ in 0..<preCountdown {
                try? await Task.sleep(nanoseconds: 1_000_000_000)
                if phase != .running { return }
            }
        }
    }

    func pause() {
        timer.pause()
        phase = .paused
    }

    func resume() {
        timer.resume()
        phase = .running
    }

    func finish() async {
        let s = await timer.finish()
        Store.shared.saveLocally(s.payload)
        await handshake?.fire(on: false)
        SilentCenter.shared.end()
        result = s
        phase = .done
        reloadHistory()
        await pushPending()
    }

    func reset() {
        result = nil
        phase = .idle
    }
}