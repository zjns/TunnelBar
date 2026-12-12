import Foundation

struct Route: Codable, Equatable, Identifiable {
    let name: String
    let remote: Int
    let local: Int
    var id: Int { remote }

    static let phone = Route(name: "ADB", remote: 15555, local: 5037)
    static let mac = Route(name: "SSH", remote: 10022, local: 22)
    static let defaults = [phone, mac]

    var command: String {
        if self == .phone { return "adb -H 127.0.0.1 -P \(remote) devices -l" }
        if self == .mac { return "ssh -p \(remote) \(NSUserName())@127.0.0.1" }
        return "127.0.0.1:\(remote)"
    }

    var spec: String { "127.0.0.1:\(remote):127.0.0.1:\(local)" }

    func issue(in routes: [Route], replacing original: Route? = nil) -> String? {
        if !Tunnel.validPorts.contains(remote) || !Tunnel.validPorts.contains(local) {
            return "端口必须是 1 到 65535 之间的整数。"
        }
        if routes.contains(where: { $0.remote == remote && $0 != original }) {
            return "MacH 的 \(remote) 端口已有映射，请换一个监听端口。"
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
        for route in routes { args += ["-R", route.spec] }
        return args + ["-l", login, "127.0.0.1"]
    }

    private(set) var ready = Set<Int>()
    private(set) var failure: String?
    var connected: Bool { failure == nil && !routes.isEmpty && ready.count == routes.count }

    // Consume complete OpenSSH diagnostic lines. Never persist the debug output.
    mutating func consume(_ line: String) {
        if line.contains("remote forward success for:") {
            for route in routes where line.contains("127.0.0.1:\(route.remote),") {
                ready.insert(route.remote)
            }
        } else if line.contains("remote port forwarding failed") || line.contains("remote forward failure for:") {
            let port = routes.first {
                line.contains("127.0.0.1:\($0.remote),") || line.hasSuffix("port \($0.remote)")
            }.map { String($0.remote) } ?? ""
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
