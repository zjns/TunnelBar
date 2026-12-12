import Foundation

enum LoginDialog {
    static var answers: [(String, Bool)] = []
    static func prompt(login: String, note: String, canSave: Bool) -> (password: String, remember: Bool)? {
        require(canSave && !answers.isEmpty, "unexpected prompt or missing host key")
        return answers.removeFirst()
    }
}

if ProcessInfo.processInfo.environment["TUNNELBAR_ASKPASS"] == "1" {
    try PasswordChannel.relay()
    exit(0)
}

var testItem: LoginPassword?
func require(_ condition: Bool, _ reason: String) {
    if !condition {
        FileHandle.standardError.write(Data((reason+"\n").utf8))
        if let testItem { try? testItem.forget() }
        exit(1)
    }
}
let args = CommandLine.arguments
if args[1] == "--test-passwords" {
    try testPasswords()
    exit(0)
}
let ports = args.dropFirst(2).map { Int($0)! }
let routes = [Route(name: "A", listener: ports[1], target: ports[4]),
              Route(name: "B", listener: ports[2], target: ports[5])]
let config = Tunnel(port: ports[0], login: NSUserName(), routes: routes)
let options = ["-o","UserKnownHostsFile=\(args[1])/hosts","-o","IdentitiesOnly=yes","-o","BatchMode=yes","-i",args[1]+"/client"]
let suite = "TunnelBarTests." + UUID().uuidString
let store = UserDefaults(suiteName: suite)!
defer { store.removePersistentDomain(forName: suite) }
let legacy = try JSONDecoder().decode(Route.self, from: Data(#"{"name":"Existing","remote":18080,"local":8080}"#.utf8))
require(legacy == Route(name: "Existing", listener: 18080, target: 8080), "legacy reverse mapping")
let initial = Session(store: store)
require(Route.forwardADB.id != Route.phone.id, "opposite port identities")
require(Route.forwardADB.arguments == ["-L","127.0.0.1:15555:127.0.0.1:5037"], "forward ADB")
require(Route.phone.arguments == ["-R","127.0.0.1:15555:127.0.0.1:5037"], "reverse ADB")
require(Route.forwardADB.issue(in: [.phone]) == nil, "opposite listeners incorrectly conflict")
require(initial.conflictsWithUU(15555), "reserved listener ignored")
require(!initial.save(Route(name: "bad", listener: initial.port, target: 9999, direction: .forward)), "UU collision")
var mixed = Tunnel()
mixed.consume("debug1: Local forwarding listening on 127.0.0.1 port 15555.")
require(mixed.ready.isEmpty, "local bind reported prematurely")
mixed.consume("debug1: Entering interactive session.")
require(mixed.ready == [Route.forwardADB.id], "local bind affected reverse status")
mixed.consume("debug1: remote forward success for: listen 127.0.0.1:15555, connect 127.0.0.1:5037")
require(mixed.ready.count == 2 && !mixed.connected, "missing SSH route")
mixed.consume("debug1: remote forward success for: listen 127.0.0.1:10022, connect 127.0.0.1:22")
require(mixed.connected, "mixed readiness")
require(initial.port == 5555, "default UU port")
for port in [1, 65535] {
    initial.saveConnection(login: NSUserName(), port: port)
    require(initial.port == port && initial.message.contains(String(port)), "port boundary or hint")
}
initial.saveConnection(login: NSUserName(), port: Tunnel.defaultPort)
require(Session(config: config, store: store).port == ports[0], "port reset was pinned")
initial.saveConnection(login: NSUserName(), port: ports[0])
let session = Session(config: Tunnel(routes: routes), options: options, store: store)
require(session.port == ports[0] && session.message.contains(String(ports[0])), "custom port not restored")
for bad in [-1, 0, 65536] {
    session.saveConnection(login: "other-user", port: bad)
    require(session.login == NSUserName() && session.port == ports[0], "invalid port accepted")
}
let extra = Route(name: "Web", listener: ports[3], target: ports[6], direction: .forward)
require(!session.save(routes[0]), "duplicate built-in port")
require(!session.save(Route(name: "bad", listener: 65536, target: 1)), "invalid listener")
require(!session.save(Route(name: "bad", listener: ports[3], target: 0)), "invalid target")
func waitFor(_ session: Session, _ phase: Session.Phase) {
    let limit = Date().addingTimeInterval(6)
    while session.phase != phase && session.phase != .failed && Date() < limit {
        RunLoop.main.run(until: Date().addingTimeInterval(0.05))
    }
    require(session.phase == phase, "expected \(phase), got \(session.phase): \(session.message)")
}
session.toggle()
defer { session.stop() }
waitFor(session, .online)
require(session.confirmed.count == 2, "incomplete registration")
require(Tunnel().login == NSUserName() && session.activeTunnel?.login == NSUserName(), "wrong default")
let other = "test-home-user"
session.saveConnection(login: NSUserName(), port: ports[1])
require(session.pending && session.activeTunnel?.port == ports[0], "changed current port")
require(session.nextTunnel.port == ports[1], "next port unchanged")
session.saveConnection(login: "  \(other)  ", port: ports[0])
require(session.pending && session.activeTunnel?.login == NSUserName(), "live login changed")
require(session.nextTunnel.arguments.suffix(3) == ["-l", other, "127.0.0.1"], "wrong next SSH login")
require(Session(store: store).login == other, "saved login lost")
require(Route.mac.command == "ssh -p 10022 \(NSUserName())@127.0.0.1", "reverse login changed")
for bad in ["", " ", "-o", "name@host", "two words", "a\nb"] {
    session.saveConnection(login: bad, port: ports[0])
    require(session.login == other, "accepted invalid login")
}
session.saveConnection(login: NSUserName(), port: ports[0])
require(!session.pending && Session(store: store).login == NSUserName(), "default restore failed")
require(Session(config: Tunnel(login: "another-user"), store: store).login == "another-user", "default was pinned")
print("Saved UU port, live port isolation, login override, session isolation, copy command, persistence and reset OK")
require(session.save(extra) && session.pending, "edit during connection")
require(!session.confirmed.contains(extra.id), "inactive route reported active")
require(!session.save(extra), "duplicate custom port")
let reload = Session(config: config, options: options, store: store)
require(reload.extra == [extra], "rule didn't persist")
session.stop()
waitFor(session, .idle)
session.toggle()
waitFor(session, .online)
require(!session.pending && session.confirmed.count == 3, "new rule wasn't applied")
for route in session.routes {
    let p = Process()
    p.executableURL = URL(fileURLWithPath: "/usr/bin/nc")
    p.arguments = ["-w", "2", "127.0.0.1", String(route.listener)]
    let out = Pipe()
    p.standardOutput = out
    p.standardInput = FileHandle.nullDevice
    try p.run()
    p.waitUntilExit()
    let data = out.fileHandleForReading.readDataToEndOfFile()
    require(String(decoding:data,as:UTF8.self) == String(route.target), "bad route")
}
print("Forward and reverse data flow verified")
let localCollision = Session(config: Tunnel(port: ports[0], routes: [extra]), options: options)
localCollision.toggle()
waitFor(localCollision, .failed)
require(localCollision.message.contains("MacO") && localCollision.message.contains(String(extra.listener)), localCollision.message)
print("Local bind collision verified")
let collision = Session(config: config, options: options)
collision.toggle()
waitFor(collision, .failed)
require(collision.message.contains("监听"), collision.message)
print("Collision handled; original remains online")
session.stop()
waitFor(session, .idle)
session.toggle()
waitFor(session, .online)
session.stop()
waitFor(session, .idle)
localCollision.toggle()
waitFor(localCollision, .online)
localCollision.stop()
waitFor(localCollision, .idle)
let changed = Route(name: "new", listener: extra.listener, target: routes[0].target)
require(session.save(changed, replacing: extra), "edit target")
require(!session.save(routes[1], replacing: changed), "edit conflicts with built-in")
require(Session(config: config, store: store).extra == [changed], "edit did not persist")
session.remove(changed)
require(Session(config: config, store: store).routes == routes, "delete did not persist")
print("Disconnect, reconnect, validation and persistence OK")

func testPasswords() throws {
    let port = Int(args[2])!
    let identity = "test-" + UUID().uuidString
    let fingerprint = args[4]
    let secret = readLine()!
    let item = LoginPassword(login: identity, port: port)
    testItem = item
    defer { try? item.forget() }
    let testTunnel = Tunnel(port: port, login: identity, routes: [
        Route(name: "test", listener: Int(args[5])!, target: port)
    ])
    let testSession = Session(config: testTunnel, options: [
        "-o", "UserKnownHostsFile=\(args[3])", "-o", "PreferredAuthentications=password"
    ])
    func attempt(_ answers: [(String,Bool)], expecting phase: Session.Phase = .online) {
        LoginDialog.answers = answers
        testSession.toggle()
        waitFor(testSession, phase)
        require(LoginDialog.answers.isEmpty, "didn't request expected password")
        if phase == .online {
            testSession.stop()
            waitFor(testSession, .idle)
        }
    }
    attempt([(secret,false)])
    let unsaved = try item.read(for: fingerprint)
    require(unsaved == nil, "opt-out ignored")
    attempt([("invalid-1",true),("invalid-2",true)], expecting: .failed)
    let invalid = try item.read(for: fingerprint)
    require(invalid == nil, "failed password persisted")
    attempt([(secret,true)])
    let saved = try item.read(for: fingerprint)
    let otherHost = try item.read(for: "SHA256:different")
    let otherUser = try LoginPassword(login: identity+"-other", port: port).read(for: fingerprint)
    let otherPort = try LoginPassword(login: identity, port: port-1).read(for: fingerprint)
    require(saved == secret && otherHost == nil && otherUser == nil && otherPort == nil, "incorrect keychain binding")
    attempt([])
    try item.save("outdated",for:fingerprint)
    attempt([(secret,true)])
    attempt([])
    try item.forget()
    let deleted = try item.read(for: fingerprint)
    require(deleted == nil, "forget failed")
    print("Password opt-in, rejection, keychain reuse, host/user/port isolation, renewal and deletion OK")
}
