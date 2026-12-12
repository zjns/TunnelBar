import Foundation

struct Route: Codable, Equatable, Identifiable {
    enum Direction: String, Codable, CaseIterable {
        case reverse, forward

        var source: String { self == .reverse ? "MacH" : "MacO" }
        var destination: String { self == .reverse ? "MacO" : "MacH" }
        var option: String { self == .reverse ? "-R" : "-L" }
    }

    let name: String
    let listener: Int
    let target: Int
    let direction: Direction
    var id: String { "\(direction.rawValue):\(listener)" }

    init(name: String, listener: Int, target: Int, direction: Direction = .reverse) {
        self.name = name
        self.listener = listener
        self.target = target
        self.direction = direction
    }

    // The first release stored reverse forwards as {name, remote, local}.
    private enum LegacyKeys: CodingKey { case remote, local }

    init(from decoder: Decoder) throws {
        let fields = try decoder.container(keyedBy: CodingKeys.self)
        name = try fields.decode(String.self, forKey: .name)
        if fields.contains(.direction) {
            direction = try fields.decode(Direction.self, forKey: .direction)
            listener = try fields.decode(Int.self, forKey: .listener)
            target = try fields.decode(Int.self, forKey: .target)
        } else {
            let old = try decoder.container(keyedBy: LegacyKeys.self)
            direction = .reverse
            listener = try old.decode(Int.self, forKey: .remote)
            target = try old.decode(Int.self, forKey: .local)
        }
    }

    static let phone = Route(name: "ADB", listener: 15555, target: 5037)
    static let forwardADB = Route(name: "ADB", listener: 15555, target: 5037, direction: .forward)
    static let mac = Route(name: "SSH", listener: 10022, target: 22)
    static let defaults = [phone, forwardADB, mac]

    var command: String {
        if self == .phone || self == .forwardADB { return "adb -H 127.0.0.1 -P \(listener) devices -l" }
        if self == .mac { return "ssh -p \(listener) \(NSUserName())@127.0.0.1" }
        return "127.0.0.1:\(listener)"
    }

    var spec: String { "127.0.0.1:\(listener):127.0.0.1:\(target)" }
    var arguments: [String] { [direction.option, spec] }

    func issue(in routes: [Route], replacing original: Route? = nil, uuPort: Int? = nil) -> String? {
        if !Tunnel.validPorts.contains(listener) || !Tunnel.validPorts.contains(target) {
            return "端口必须是 1 到 65535 之间的整数。"
        }
        if direction == .forward && listener == uuPort {
            return "MacO 的 \(listener) 端口已用于 UU 映射，请换一个监听端口。"
        }
        if routes.contains(where: { $0.id == id && $0 != original }) {
            return "\(direction.source) 的 \(listener) 端口已有映射，请换一个监听端口。"
        }
        return nil
    }
}

struct Tunnel {
    static let defaultPort = 5555
    static let validPorts = 1...65535
    var port = Tunnel.defaultPort
    var login = NSUserName()
    var routes = Route.defaults

    static func validLogin(_ name: String) -> Bool {
        !name.isEmpty && !name.hasPrefix("-") && !name.contains("@") &&
            !name.unicodeScalars.contains { CharacterSet.whitespacesAndNewlines.contains($0) || CharacterSet.controlCharacters.contains($0) }
    }

    var arguments: [String] {
        // Only the requested forwards, no extra sessions or forwards from ~/.ssh/config.
        var args = ["-F", "/dev/null", "-vNT", "-p", String(port),
                    "-o", "ExitOnForwardFailure=yes", "-o", "ConnectTimeout=10",
                    "-o", "ServerAliveInterval=30", "-o", "ServerAliveCountMax=3",
                    "-o", "StrictHostKeyChecking=yes", "-o", "UpdateHostKeys=no",
                    "-o", "NumberOfPasswordPrompts=2", "-o", "ForwardAgent=no",
                    "-o", "PreferredAuthentications=publickey,password"]
        for route in routes { args += route.arguments }
        return args + ["-l", login, "127.0.0.1"]
    }

    private(set) var ready = Set<Route.ID>()
    private(set) var failure: String?
    var connected: Bool { failure == nil && !routes.isEmpty && ready.count == routes.count }

    // Consume complete OpenSSH diagnostic lines. Never persist the debug output.
    mutating func consume(_ line: String) {
        let line = line.trimmingCharacters(in: .newlines)
        if line == "debug1: Entering interactive session." {
            // OpenSSH prints "Local forwarding listening" before bind(). With
            // ExitOnForwardFailure it reaches this point only after successful binds.
            ready.formUnion(routes.filter { $0.direction == .forward }.map(\.id))
        } else if line.hasPrefix("debug1: remote forward success for:") {
            for route in routes where route.direction == .reverse && line.contains("127.0.0.1:\(route.listener),") {
                ready.insert(route.id)
            }
        } else if line.hasPrefix("bind [127.0.0.1]:") {
            let listener = line.split(separator: ":").dropFirst().first.map(String.init) ?? ""
            failure = "MacO 无法监听 \(listener)。请检查端口占用情况和 UU 映射。"
        } else if line.contains("Could not request local forwarding") {
            if failure == nil { failure = "MacO 无法建立正向转发，请检查监听端口。" }
        } else if line.contains("remote port forwarding failed") || line.contains("remote forward failure for:") {
            let port = routes.first {
                $0.direction == .reverse && (line.contains("127.0.0.1:\($0.listener),") || line.hasSuffix("port \($0.listener)"))
            }.map { String($0.listener) } ?? ""
            failure = "MacH 无法监听 \(port)。请检查旧隧道是否仍在运行，或 SSH 是否允许转发。"
        } else if line.contains("Host key verification failed") || line.contains("REMOTE HOST IDENTIFICATION") {
            failure = "MacH 身份未验证。请在 MacO 终端核对 [127.0.0.1]:\(port) 的主机指纹。"
        } else if line.contains("Permission denied (") {
            failure = "未通过 MacH 登录验证。请检查用户名、密码或公钥授权。"
        } else if failure == nil {
            if line.contains("Connection refused") && !line.contains("channel ") {
                failure = "无法连接本机 \(port) 端口。请打开 UU 到 MacH 的映射。"
            } else if line.contains("timed out") || line.contains("No route to host") {
                failure = "连接超时，请检查 UU 映射和网络。"
            }
        }
    }
}
