import Foundation

// MARK: - 配置

/// 口令不进代码库。CI 编译时用 `-DTOKEN_...` 之类的方式注入，
/// 本地开发时从 Info.plist 的 `MeditationToken` 读（打 Xcode 时自己填）。
/// 仓库现在是公开的，任何硬编码的口令都会随代码一起公开，所以这条不能省。
enum Config {
    /// Muse 的接收端。裸 IP + HTTP，手表和手机都能直连。
    static let endpoint = URL(string: "http://47.102.104.164:8080/meditation-submit")!

    /// 令牌：优先用环境变量（CI 注入），其次 Info.plist。
    static let token: String = {
        if let t = ProcessInfo.processInfo.environment["MED_TOKEN"], !t.isEmpty { return t }
        if let t = Bundle.main.object(forInfoDictionaryKey: "MeditationToken") as? String, !t.isEmpty { return t }
        return ""
    }()

    private static var q: String { token.isEmpty ? "" : "&k=\(token)" }

    /// 免打扰的两种握手（服务器目前没这两个路由，保留以备将来）
    static var focusOnURL: URL { URL(string: "http://47.102.104.164:8080/med/focus?on=1\(q)")! }
    static var focusOffURL: URL { URL(string: "http://47.102.104.164:8080/med/focus?off=1\(q)")! }
    static var focusScheduleURL: URL { URL(string: "http://47.102.104.164:8080/med/focus/schedule")! }
}

// MARK: - 排队的记录

struct Envelope: Codable, Identifiable {
    var id: String { payload.session_id }
    var payload: SubmitPayload
    var createdAt: Date
    var attempts: Int = 0
    var lastError: String?
    var deliveredAt: Date?
}

// MARK: - 本地库

/// 全本地：打坐记录 + 待发队列。服务器只是备份和给 Muse 看的地方，不是唯一副本。
final class Store {
    static let shared = Store()
    private let maxQueue = 30

    private let dir: URL
    private(set) var queue: [Envelope] = []
    private(set) var delivered: [Envelope] = []

    init() {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? FileManager.default.temporaryDirectory
        dir = base.appendingPathComponent("Meditation", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        queue = read("queue.json") ?? []
        delivered = read("delivered.json") ?? []
    }

    private func read<T: Decodable>(_ name: String) -> T? {
        guard let data = try? Data(contentsOf: dir.appendingPathComponent(name)) else { return nil }
        let dec = JSONDecoder()
        dec.dateDecodingStrategy = .iso8601
        return try? dec.decode(T.self, from: data)
    }

    private func write<T: Encodable>(_ value: T, _ name: String) {
        let enc = JSONEncoder()
        enc.dateEncodingStrategy = .iso8601
        enc.outputFormatting = [.prettyPrinted]
        guard let data = try? enc.encode(value) else { return }
        try? data.write(to: dir.appendingPathComponent(name), options: .atomic)
    }

    var allSessions: [SubmitPayload] {
        (queue.filter { $0.deliveredAt == nil }.map(\.payload) + delivered.map(\.payload))
            .sorted { $0.start_time > $1.start_time }
    }

    func insert(_ p: SubmitPayload) {
        guard !queue.contains(where: { $0.payload.session_id == p.session_id }),
              !delivered.contains(where: { $0.payload.session_id == p.session_id }) else { return }
        queue.append(Envelope(payload: p, createdAt: Date()))
        if queue.count > maxQueue { queue.removeFirst(queue.count - maxQueue) }
        write(queue, "queue.json")
    }

    func update() {
        write(queue, "queue.json")
        write(delivered, "delivered.json")
    }

    func saveLocally(_ p: SubmitPayload) {
        insert(p)
        update()
    }
}