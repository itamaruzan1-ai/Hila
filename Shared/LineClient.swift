import Foundation
import Network

enum LampError: LocalizedError {
    case notReachable, timeout, closed, rejected(String), noAddress
    var errorDescription: String? {
        switch self {
        case .notReachable: return "אין תשובה מהמכשיר"
        case .timeout: return "המכשיר לא ענה בזמן"
        case .closed: return "החיבור נסגר"
        case .rejected(let m): return "המכשיר דחה את הפקודה: \(m)"
        case .noAddress: return "לא נמצאה כתובת"
        }
    }
}

/// The last lines sent and received, for the connection test screen
final class WireLog {
    static let shared = WireLog()
    private let lock = NSLock()
    private var lines: [String] = []
    private(set) var sent = 0
    func add(_ s: String) {
        lock.lock(); defer { lock.unlock() }
        if s.hasPrefix("→") { sent += 1 }
        lines.append(s.trimmingCharacters(in: .whitespacesAndNewlines))
        if lines.count > 60 { lines.removeFirst(lines.count - 60) }
    }
    var text: String {
        lock.lock(); defer { lock.unlock() }
        return lines.joined(separator: "\n")
    }
}

/// One TCP connection that talks JSON, one object per \r\n line. Both lamps work this way.
final class LineClient {
    typealias Object = [String: Any]

    private let conn: NWConnection
    private let queue = DispatchQueue(label: "line-client")
    private let tag: String
    private let idKey: String
    private var buffer = Data()
    private var waiting: [String: CheckedContinuation<Object, Error>] = [:]
    private var opening: CheckedContinuation<Void, Error>?
    private var dead = false
    /// Messages that are not an answer to a request
    var onEvent: ((Object) -> Void)?
    var onClose: (() -> Void)?

    convenience init(host: String, port: UInt16, idKey: String) {
        let opt = NWProtocolTCP.Options()
        opt.noDelay = true
        opt.enableKeepalive = true
        opt.keepaliveIdle = 20
        let p = NWParameters(tls: nil, tcp: opt)
        p.prohibitedInterfaceTypes = [.cellular]
        p.preferNoProxies = true
        self.init(NWConnection(host: NWEndpoint.Host(host), port: NWEndpoint.Port(rawValue: port)!, using: p),
                  tag: host, idKey: idKey)
    }

    init(_ c: NWConnection, tag: String, idKey: String) {
        conn = c
        self.tag = tag
        self.idKey = idKey
    }

    var isAlive: Bool { queue.sync { !dead } }

    func open(timeout: Double) async throws {
        try await withCheckedThrowingContinuation { (k: CheckedContinuation<Void, Error>) in
            queue.async {
                self.opening = k
                self.conn.stateUpdateHandler = { [weak self] s in
                    guard let self else { return }
                    switch s {
                    case .ready:
                        self.opening?.resume()
                        self.opening = nil
                        self.receive()
                    case .failed, .cancelled:
                        self.die(.notReachable)
                    default: break // .waiting: local-network permission may still be pending
                    }
                }
                self.conn.start(queue: self.queue)
                self.queue.asyncAfter(deadline: .now() + timeout) {
                    if self.opening != nil { self.die(.notReachable) }
                }
            }
        }
    }

    private func receive() {
        conn.receive(minimumIncompleteLength: 1, maximumLength: 8192) { [weak self] data, _, done, err in
            guard let self, !self.dead else { return }
            if let data { self.buffer.append(data) }
            while let r = self.buffer.range(of: Data([13, 10])) {
                let line = self.buffer.subdata(in: self.buffer.startIndex..<r.lowerBound)
                self.buffer.removeSubrange(self.buffer.startIndex..<r.upperBound)
                self.handle(line)
            }
            if done || err != nil || self.buffer.count > 65536 { self.die(.closed) } else { self.receive() }
        }
    }

    private func handle(_ line: Data) {
        guard !line.isEmpty else { return }
        WireLog.shared.add("← \(tag) " + String(decoding: line, as: UTF8.self))
        guard let o = (try? JSONSerialization.jsonObject(with: line)) as? Object else { return }
        if let id = o[idKey], let k = waiting.removeValue(forKey: "\(id)") {
            k.resume(returning: o)
        } else {
            onEvent?(o)
        }
    }

    private func die(_ e: LampError) {
        guard !dead else { return }
        dead = true
        conn.stateUpdateHandler = nil
        conn.cancel()
        opening?.resume(throwing: e)
        opening = nil
        let w = waiting
        waiting = [:]
        w.values.forEach { $0.resume(throwing: e) }
        onClose?()
    }

    func close() { queue.async { self.die(.closed) } }

    private func write(_ o: Object) {
        guard var data = try? JSONSerialization.data(withJSONObject: o, options: [.sortedKeys, .withoutEscapingSlashes]) else { return }
        WireLog.shared.add("→ \(tag) " + String(decoding: data, as: UTF8.self))
        data.append(contentsOf: [13, 10])
        conn.send(content: data, completion: .contentProcessed { [weak self] e in
            if e != nil { self?.die(.closed) }
        })
    }

    /// Fire and forget
    func post(_ o: Object) { queue.async { if !self.dead { self.write(o) } } }

    func request(_ o: Object, id: String, timeout: Double = 2.5) async throws -> Object {
        try await withCheckedThrowingContinuation { k in
            queue.async {
                guard !self.dead else { return k.resume(throwing: LampError.closed) }
                self.waiting[id] = k
                self.write(o)
                self.queue.asyncAfter(deadline: .now() + timeout) {
                    self.waiting.removeValue(forKey: id)?.resume(throwing: LampError.timeout)
                }
            }
        }
    }
}
