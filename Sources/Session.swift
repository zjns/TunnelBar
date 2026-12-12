import Foundation
import SwiftUI

final class Session: ObservableObject {
    enum Phase { case idle, starting, online, stopping, failed }
    @Published private(set) var phase = Phase.idle
    @Published private(set) var message = ""
    @Published private(set) var confirmed: Set<Route.ID> = []

    @Published private(set) var extra: [Route] = []
    @Published private(set) var activeTunnel: Tunnel?
    var active: [Route] { activeTunnel?.routes ?? [] }
    @Published private(set) var login: String
    @Published private(set) var port: Int
    private static let portKey = "uuLocalPort"
    private var mappingHint: String {
        "在 MacO 上打开 UU，保持 \(port) → MacH 的 22 端口映射。"
    }
    private static let loginKey = "macHLogin"
    private let store: UserDefaults?
    private static let storageKey = "extraRoutes"
    var routes: [Route] { config.routes + extra }
    var pending: Bool {
        guard let activeTunnel else { return false }
        return activeTunnel.login != login || activeTunnel.port != port || active.map(\.arguments) != routes.map(\.arguments)
    }

    var nextTunnel: Tunnel { Tunnel(port: port, login: login, routes: routes) }

    private var process: Process?
    private let config: Tunnel
    private let options: [String]

    init(config: Tunnel = Tunnel(), options: [String] = [], store: UserDefaults? = nil) {
        self.config = config
        self.options = options
        self.store = store
        let savedLogin = store?.string(forKey: Self.loginKey) ?? ""
        login = Tunnel.validLogin(savedLogin) ? savedLogin : config.login
        let savedPort = store?.integer(forKey: Self.portKey) ?? 0
        port = Tunnel.validPorts.contains(savedPort) ? savedPort : config.port
        message = mappingHint
        if let data = store?.data(forKey: Self.storageKey),
           let saved = try? JSONDecoder().decode([Route].self, from: data) {
            for route in saved where route.issue(in: routes) == nil { extra.append(route) }
        }
    }

    func conflictsWithUU(_ port: Int) -> Bool {
        routes.contains { $0.direction == .forward && $0.listener == port }
    }

    func saveConnection(login name: String, port newPort: Int) {
        let value = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard Tunnel.validLogin(value), Tunnel.validPorts.contains(newPort), !conflictsWithUU(newPort) else { return }
        login = value
        port = newPort
        if newPort == config.port {
            store?.removeObject(forKey: Self.portKey)
        } else {
            store?.set(newPort, forKey: Self.portKey)
        }
        if process == nil { set(.idle, mappingHint) }
        if value == config.login {
            store?.removeObject(forKey: Self.loginKey)
        } else {
            store?.set(value, forKey: Self.loginKey)
        }
    }

    @discardableResult
    func save(_ route: Route, replacing original: Route? = nil) -> Bool {
        guard route.issue(in: routes, replacing: original, uuPort: port) == nil else { return false }
        if let original {
            guard let index = extra.firstIndex(of: original) else { return false }
            extra[index] = route
        } else {
            extra.append(route)
        }
        persist()
        return true
    }

    func remove(_ route: Route) {
        extra.removeAll { $0 == route }
        persist()
    }

    private func persist() {
        store?.set(try? JSONEncoder().encode(extra), forKey: Self.storageKey)
    }

    var onChange: ((Phase) -> Void)?

    func set(_ phase: Phase, _ text: String) {
        self.phase = phase
        message = text
        onChange?(phase)
    }

    func toggle() {
        if process != nil { stop(); return }
        guard !conflictsWithUU(port) else {
            set(.failed, "MacO 的 \(port) 端口与正向转发冲突。请调整 UU 本地端口或转发规则。")
            return
        }
        let ssh = Process()
        let output = Pipe()
        let config = nextTunnel
        ssh.executableURL = URL(fileURLWithPath: "/usr/bin/ssh")
        ssh.arguments = options + config.arguments
        let passwords: PasswordChannel
        do { passwords = try PasswordChannel(tunnel: config) } catch {
            set(.failed, "无法初始化登录验证。请重试。")
            return
        }
        ssh.standardInput = passwords.client
        ssh.standardOutput = FileHandle.nullDevice
        ssh.standardError = output
        var env = ProcessInfo.processInfo.environment
        env["SSH_ASKPASS"] = Bundle.main.executablePath
        env["SSH_ASKPASS_REQUIRE"] = "force"
        env["TUNNELBAR_ASKPASS"] = "1"
        env["LC_ALL"] = "C"
        ssh.environment = env
        confirmed = []
        set(.starting, "正在连接 MacH，等待身份验证和端口确认…")
        do { try ssh.run() } catch {
            set(.failed, "无法启动系统 SSH。\(error.localizedDescription)")
            return
        }
        try? passwords.client.close()
        passwords.observe { [weak self, weak passwords, weak ssh] in
            guard let self, let ssh, self.process === ssh, self.phase == .starting, ssh.isRunning else {
                passwords?.close()
                return
            }
            passwords?.respond()
        }
        activeTunnel = config
        process = ssh
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            var state = config
            var buffer = Data()
            let stream = output.fileHandleForReading
            while true {
                let bytes = stream.availableData
                if bytes.isEmpty { break }
                buffer.append(bytes)
                while let end = buffer.firstIndex(of: 10) {
                    let old = state.ready
                    let line = String(decoding: buffer[..<end], as: UTF8.self)
                    if line.hasPrefix("debug1: Server host key: ") {
                        DispatchQueue.main.async { passwords.identify(line) }
                    }
                    state.consume(line)
                    buffer.removeSubrange(...end)
                    if old != state.ready {
                        let snapshot = state
                        DispatchQueue.main.async { [weak self] in
                            guard let self, self.process === ssh, self.phase == .starting else { return }
                            self.confirmed = snapshot.ready
                            if snapshot.connected {
                                do { try passwords.authenticated() } catch {
                                    self.set(.online, "已连接，但密码未能保存到钥匙串。下次连接时请重新输入。")
                                    return
                                }
                                self.set(.online, "已建立 \(snapshot.ready.count) 条转发。关闭窗口后，连接会在菜单栏保持。")
                            }
                        }
                    }
                }
            }
            ssh.waitUntilExit()
            let error = state.failure ?? "SSH 连接已中断。请确认 UU 映射仍开启，再重新连接。"
            DispatchQueue.main.async { [weak self] in
                guard let self, self.process === ssh else { return }
                passwords.close()
                self.process = nil
                self.activeTunnel = nil
                self.confirmed = []
                if self.phase == .stopping {
                    self.set(.idle, "已断开。UU 映射保持不变，可以随时重新连接。")
                } else {
                    self.set(.failed, error)
                }
            }
        }
    }

    func stop() {
        guard let ssh = process else { return }
        set(.stopping, "正在关闭本次建立的隧道…")
        if ssh.isRunning { ssh.terminate() }
    }
}
