import Foundation

// MARK: - 配置

enum Config {
    /// Muse 的接收端。裸 IP + HTTP，手表和手机都能直连。
    static let endpoint = URL(string: "http://47.102.104.164:8080/meditation-submit")!
    static let token = "A33bR5lQuiHBxlDcfxnnuCrWRle4bXEJ"

    /// 免打扰的两种握手
    /// - 前台瞬间握手：App 正开着时点按钮，直接告诉服务器「现在开/关」
    /// - 预约登记：把整段时间交给服务器，手机锁着也能按点开/关
    static let focusOnURL = URL(string: "http://47.102.104.164:8080/med/focus?on=1&k=A33bR5lQuiHBxlDcfxnnuCrWRle4bXEJ")!
    static let focusOffURL = URL(string: "http://47.102.104.164:8080/med/focus?off=1&k=A33bR5lQuiHBxlDcfxnnuCrWRle4bXEJ")!
    static let focusScheduleURL = URL(string: "http://47.102.104.164:8080/med/focus/schedule")!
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
/// 队列上限 30 条：超了丢最旧的，但只在「今天」范围内丢 —— 昨天的记录不放。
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
        if queue.count > maxQueue {
            // 只裁掉已经送出过的与最旧的，保留最近 30 条
            queue.removeFirst(queue.count - maxQueue)
        }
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