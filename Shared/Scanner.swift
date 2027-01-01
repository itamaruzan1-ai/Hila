import Foundation
import Darwin

enum LocalNetwork {
    /// Our Wi-Fi IPv4 addresses
    static func addresses() -> [String] {
        var out: [String] = []
        var head: UnsafeMutablePointer<ifaddrs>?
        guard getifaddrs(&head) == 0 else { return [] }
        defer { freeifaddrs(head) }
        var p = head
        while let i = p?.pointee {
            defer { p = i.ifa_next }
            guard let a = i.ifa_addr, a.pointee.sa_family == UInt8(AF_INET) else { continue }
            let n = String(cString: i.ifa_name)
            guard n.hasPrefix("en") || n.hasPrefix("lo") else { continue }
            var buf = [CChar](repeating: 0, count: Int(NI_MAXHOST))
            getnameinfo(a, socklen_t(a.pointee.sa_len), &buf, socklen_t(buf.count), nil, 0, NI_NUMERICHOST)
            out.append(String(cString: buf))
        }
        return out.sorted { a, _ in !a.hasPrefix("127.") }
    }

    static func prefix(_ ip: String) -> String { ip.split(separator: ".").prefix(3).joined(separator: ".") + "." }

    /// The address of ours that a device on the same network can reach
    static func address(facing host: String) -> String? {
        let mine = addresses()
        if host.hasPrefix("127.") { return "127.0.0.1" }
        let real = mine.filter { !$0.hasPrefix("127.") && !$0.hasPrefix("169.254.") }
        return real.first { prefix($0) == prefix(host) } ?? real.first
    }
}

struct FoundDevice: Identifiable, Equatable {
    enum Kind { case lamp, strip }
    var id: String { host }
    var kind: Kind
    var host: String
    var detail: String
}

enum Scanner {
    /// Tries every address on the home network, for the kinds asked
    static func find(_ kinds: Set<FoundDevice.Kind>) async -> [FoundDevice] {
        let me = LocalNetwork.addresses().filter { !$0.hasPrefix("127.") && !$0.hasPrefix("169.254.") }
        let hosts = Set(me.map(LocalNetwork.prefix)).sorted().flatMap { p in (1...254).map { p + "\($0)" } }
        let jobs = hosts.filter { !me.contains($0) }.flatMap { h in kinds.map { (h, $0) } }
        return await withTaskGroup(of: FoundDevice?.self) { g in
            var next = 0
            var out: [FoundDevice] = []
            func add() {
                guard next < jobs.count, !Task.isCancelled else { return }
                let (h, k) = jobs[next]
                next += 1
                g.addTask { await probe(h, k) }
            }
            for _ in 0..<60 { add() }
            while let r = await g.next() {
                if let r { out.append(r) }
                add()
            }
            return out.sorted { $0.host < $1.host }
        }
    }

    static func probe(_ host: String, _ kind: FoundDevice.Kind) async -> FoundDevice? {
        let port = kind == .lamp ? Yeelight.port : CozyLife.port
        let c = LineClient(host: host, port: port, idKey: kind == .lamp ? "id" : "sn")
        defer { c.close() }
        guard (try? await c.open(timeout: 1)) != nil else { return nil }
        switch kind {
        case .lamp:
            guard let r = try? await c.request(["id": 1, "method": "get_prop", "params": ["bg_power"]], id: "1"),
                  let v = (r["result"] as? [Any])?.first.map({ "\($0)" }) else { return nil }
            // Only lamps with a coloured ring answer this one
            guard !v.isEmpty else { return nil }
            return FoundDevice(kind: .lamp, host: host, detail: "Yeelight")
        case .strip:
            let sn = "\(Int(Date().timeIntervalSince1970 * 1000))"
            guard let r = try? await c.request(["cmd": 0, "pv": 0, "sn": sn, "msg": [String: Any]()], id: sn),
                  let m = r["msg"] as? [String: Any], let did = m["did"] as? String else { return nil }
            // dtp 00 is a plug or a switch, not a light
            if m["dtp"] as? String == "00" { return nil }
            return FoundDevice(kind: .strip, host: host, detail: "CozyLife " + did.suffix(4))
        }
    }
}
