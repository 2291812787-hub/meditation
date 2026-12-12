import Foundation
import Network

// MARK: - 发到服务器

/// 策略：
///   1. 打坐一结束立刻发。**手表优先自己直连**（蜂窝/WiFi），不经手机。
///   2. 手表发不出去 → 留在手表本地队列，试着交给手机；手机也发不出去就继续排。
///   3. 401/400 是「这条根本不会被收」——不重试，留证据但不堵队列。
///   同一条重发多次无害：session_id 固定，Muse 合并时去重。
final class Uploader {
    static let shared = Uploader(store: .shared)
    private let store: Store
    private var running = false

    init(store: Store) { self.store = store }

    /// 现在有没有网。手表上要判断「该不该现在发」，没网直接排队省电。
    static func hasNetwork() async -> Bool {
        await withCheckedContinuation { (c: CheckedContinuation<Bool, Never>) in
            let mon = NWPathMonitor()
            var done = false
            mon.pathUpdateHandler = { p in
                guard !done else { return }
                done = true
                if p.status == .satisfied {
                    mon.cancel(); c.resume(returning: true)
                }
            }
            mon.start(queue: DispatchQueue.global())
            DispatchQueue.global().asyncAfter(deadline: .now() + 4) {
                guard !done else { return }
                done = true
                mon.cancel(); c.resume(returning: false)
            }
        }
    }

    @MainActor
    @discardableResult
    func flush() async -> [String] {
        guard !running else { return [] }
        running = true
        defer { running = false }
        var results: [String] = []

        let ids = store.queue.filter { $0.deliveredAt == nil }.map(\.payload.session_id)
        for id in ids {
            guard let idx = store.queue.firstIndex(where: { $0.payload.session_id == id }) else { continue }
            var env = store.queue[idx]
            env.attempts += 1
            do {
                let resp = try await post(env.payload)
                env.deliveredAt = Date()
                env.lastError = nil
                store.queue.remove(at: idx)
                store.delivered.append(env)
                store.update()
                results.append("✅ \(Fmt.short(Fmt.date(from: env.payload.start_time) ?? Date())) 已存 \(resp)")
            } catch let e as SubmitError where e.permanent {
                env.lastError = e.description
                store.queue[idx] = env
                store.update()
                results.append("⛔️ 被拒：\(e.description)")
            } catch {
                env.lastError = (error as? LocalizedError)?.errorDescription ?? "\(error)"
                store.queue[idx] = env
                store.update()
                results.append("⏳ 暂未发出：\(env.lastError!)")
            }
        }
        return results
    }

    func probe(_ p: SubmitPayload) async throws -> String { try await post(p) }

    private func post(_ p: SubmitPayload) async throws -> String {
        // 口令为空说明构建时没注入进去 —— 直接报清楚，别让用户只看到 401
        guard !Config.token.isEmpty else {
            throw SubmitError("本机没有口令（构建时没注入）", permanent: true)
        }
        var req = URLRequest(url: Config.endpoint)
        req.httpMethod = "POST"
        req.timeoutInterval = 20
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.setValue(Config.token, forHTTPHeaderField: "X-Meditation-Token")
        req.httpBody = try JSONEncoder().encode(p)

        // 服务器是裸 IP + HTTP，默认会走蜂窝；手表上指定允许省钱模式外的一切网络
        let cfg = URLSessionConfiguration.ephemeral
        cfg.waitsForConnectivity = false
        let session = URLSession(configuration: cfg)

        let (data, resp) = try await session.data(for: req)
        let code = (resp as? HTTPURLResponse)?.statusCode ?? 0
        let body = String(data: data, encoding: .utf8) ?? ""
        switch code {
        case 200...299:
            if let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
               let stored = obj["stored"] as? String { return stored }
            return body.isEmpty ? "ok" : body
        case 401: throw SubmitError("401 口令不对", permanent: true)
        case 400: throw SubmitError("400 数据格式不对：\(body)", permanent: true)
        default: throw SubmitError("HTTP \(code) \(body.prefix(120))", permanent: false)
        }
    }
}

struct SubmitError: LocalizedError, CustomStringConvertible {
    let message: String
    let permanent: Bool
    init(_ m: String, permanent: Bool) { self.message = m; self.permanent = permanent }
    var errorDescription: String? { message }
    var description: String { message }
}