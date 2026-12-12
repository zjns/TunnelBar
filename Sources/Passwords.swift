import Foundation
import Security

// Only the main app accesses the keychain. Bind the stored secret to the SSH host key
// as well as the account and port, since a UU rule can be redirected to another Mac.
struct LoginPassword {
    let login: String
    let port: Int
    private var query: [String: Any] {
        [kSecClass as String: kSecClassGenericPassword,
         kSecAttrService as String: "local.kofua.TunnelBar.MacH",
         kSecAttrAccount as String: "\(login)@127.0.0.1:\(port)"]
    }

    private struct Entry: Codable {
        let fingerprint: String
        let password: String
    }

    func read(for fingerprint: String) throws -> String? {
        guard !fingerprint.isEmpty else { return nil }
        var request = query
        request[kSecReturnData as String] = true
        var result: CFTypeRef?
        let status = SecItemCopyMatching(request as CFDictionary, &result)
        if status == errSecItemNotFound { return nil }
        try check(status)
        guard let data = result as? Data else { return nil }
        let entry = try JSONDecoder().decode(Entry.self, from: data)
        return entry.fingerprint == fingerprint ? entry.password : nil
    }

    func save(_ password: String, for fingerprint: String) throws {
        guard !fingerprint.isEmpty, !password.isEmpty else { throw NSError(domain: NSOSStatusErrorDomain, code: Int(errSecParam)) }
        let data = try JSONEncoder().encode(Entry(fingerprint: fingerprint, password: password))
        var item = query
        item[kSecAttrLabel as String] = "TunnelBar · \(login)@MacH · UU \(port)"
        item[kSecValueData as String] = data
        let status = SecItemAdd(item as CFDictionary, nil)
        if status == errSecDuplicateItem {
            try check(SecItemUpdate(query as CFDictionary, [kSecValueData as String: data] as CFDictionary))
        } else {
            try check(status)
        }
    }

    func forget() throws {
        let status = SecItemDelete(query as CFDictionary)
        if status != errSecItemNotFound { try check(status) }
    }

    private func check(_ status: OSStatus) throws {
        if status != errSecSuccess { throw NSError(domain: NSOSStatusErrorDomain, code: Int(status)) }
    }
}

// A private, unnamed socket pair. Only the ssh process started by this session
// inherits the client end on stdin (-N). The askpass child cannot query the keychain.
final class PasswordChannel {
    let client: FileHandle
    private let server: FileHandle
    let account: LoginPassword
    private(set) var fingerprint: String?
    private var pending: String?
    private var requested = false

    init(tunnel: Tunnel) throws {
        var fds: [Int32] = [-1, -1]
        guard socketpair(AF_UNIX, SOCK_STREAM, 0, &fds) == 0 else {
            throw NSError(domain: NSPOSIXErrorDomain, code: Int(errno))
        }
        var yes: Int32 = 1
        for fd in fds {
            _ = fcntl(fd, F_SETFD, FD_CLOEXEC)
            _ = setsockopt(fd, SOL_SOCKET, SO_NOSIGPIPE, &yes, socklen_t(MemoryLayout<Int32>.size))
        }
        server = FileHandle(fileDescriptor: fds[0], closeOnDealloc: true)
        client = FileHandle(fileDescriptor: fds[1], closeOnDealloc: true)
        account = LoginPassword(login: tunnel.login, port: tunnel.port)
    }

    func observe(_ respond: @escaping () -> Void) {
        server.readabilityHandler = { stream in
            guard (try? stream.read(upToCount: 1)) == Data([1]) else {
                stream.readabilityHandler = nil
                return
            }
            // Run the modal login prompt outside a main-queue block so AppKit can
            // continue processing queued UI work while the dialog is open.
            DispatchQueue.main.async {
                RunLoop.main.perform(inModes: [.default]) { respond() }
            }
        }
    }

    func identify(_ line: String) {
        guard fingerprint == nil, line.hasPrefix("debug1: Server host key: "),
              let key = line.split(whereSeparator: \.isWhitespace).last, key.hasPrefix("SHA256:") else { return }
        fingerprint = String(key)
    }

    // Never reuse a rejected password on a second prompt.
    func respond() {
        let first = !requested
        requested = true
        pending = nil
        var note = ""
        if first, let fingerprint {
            do {
                if let stored = try account.read(for: fingerprint) {
                    send(stored)
                    return
                }
            } catch {
                note = "无法读取钥匙串，请手动输入。\n"
            }
        } else if !first {
            note = "上次密码未通过验证，请重新输入。\n"
        }
        guard let answer = LoginDialog.prompt(login: account.login, note: note, canSave: fingerprint != nil) else {
            close()
            return
        }
        if answer.remember { pending = answer.password }
        send(answer.password)
    }

    private func send(_ password: String) {
        do { try server.write(contentsOf: Data((password + "\n").utf8)) }
        catch { close() }
    }

    func authenticated() throws {
        defer { close() }
        if let pending, let fingerprint {
            try account.save(pending, for: fingerprint)
        }
    }

    func close() {
        pending = nil
        server.readabilityHandler = nil
        try? server.close()
    }

    static func relay() throws {
        let socket = FileHandle.standardInput
        try socket.write(contentsOf: Data([1]))
        var reply = Data()
        while true {
            let chunk = socket.availableData
            if chunk.isEmpty { break }
            reply.append(chunk)
            if reply.last == 10 {
                try FileHandle.standardOutput.write(contentsOf: reply)
                return
            }
        }
        exit(1)
    }
}
