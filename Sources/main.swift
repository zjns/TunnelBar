import AppKit
import SwiftUI

// OpenSSH invokes this mode only when its agent and existing keys were insufficient.
// The answer goes through OpenSSH's private pipe, never through argv or settings.
func askPass() -> Never {
    let parent = getppid()
    guard parent > 1, CommandLine.arguments.count == 2 else { exit(1) }
    let request = CommandLine.arguments[1]
    if request.trimmingCharacters(in: .whitespaces).lowercased().hasSuffix("password:") {
        do { try PasswordChannel.relay(); exit(0) } catch { exit(1) }
    }
    guard request.lowercased().contains("passphrase") else { exit(1) }
    let app = NSApplication.shared
    app.setActivationPolicy(.accessory)
    let alert = NSAlert()
    alert.messageText = "解锁 SSH 密钥"
    alert.informativeText = request
    let field = NSSecureTextField(frame: NSRect(x: 0, y: 0, width: 300, height: 26))
    field.placeholderString = "密钥口令"
    alert.accessoryView = field
    alert.addButton(withTitle: "解锁")
    alert.addButton(withTitle: "取消").keyEquivalent = "\u{1b}"
    alert.window.initialFirstResponder = field
    let timer = Timer(timeInterval: 0.4, repeats: true) { _ in
        if getppid() != parent { exit(1) }
    }
    RunLoop.main.add(timer, forMode: .modalPanel)
    app.activate(ignoringOtherApps: true)
    guard alert.runModal() == .alertFirstButtonReturn, getppid() == parent else { exit(1) }
    FileHandle.standardOutput.write(Data((field.stringValue + "\n").utf8))
    exit(0)
}
if ProcessInfo.processInfo.environment["TUNNELBAR_ASKPASS"] == "1" { askPass() }

enum LoginDialog {
    private final class PasswordField: NSSecureTextField {
        @objc func refreshCaret() {
            if currentEditor() == nil { window?.makeFirstResponder(self) }
            (currentEditor() as? NSTextView)?.updateInsertionPointStateAndRestartTimer(true)
        }

        override func mouseDown(with event: NSEvent) {
            super.mouseDown(with: event)
            refreshCaret()
        }
    }

    static func prompt(login: String, note: String, canSave: Bool) -> (password: String, remember: Bool)? {
        let alert = NSAlert()
        alert.messageText = "登录 MacH"
        alert.informativeText = note + "请输入 MacH 上 \(login) 的登录密码。"
        let field = PasswordField(frame: NSRect(x: 0, y: 33, width: 300, height: 26))
        field.placeholderString = "MacH 登录密码"
        let remember = NSButton(checkboxWithTitle: "在此 Mac 的钥匙串中记住密码", target: field, action: #selector(PasswordField.refreshCaret))
        remember.state = .off
        remember.isEnabled = canSave
        if !remember.isEnabled { remember.toolTip = "未能识别 SSH 主机指纹，本次仅可手动登录。" }
        remember.frame = NSRect(x: 0, y: 0, width: 300, height: 24)
        let view = NSView(frame: NSRect(x: 0, y: 0, width: 300, height: 60))
        view.addSubview(field)
        view.addSubview(remember)
        alert.accessoryView = view
        alert.addButton(withTitle: "登录")
        alert.addButton(withTitle: "取消").keyEquivalent = "\u{1b}"
        alert.window.initialFirstResponder = field
        NSApp.activate(ignoringOtherApps: true)
        defer { field.stringValue = "" }
        guard alert.runModal() == .alertFirstButtonReturn, !field.stringValue.isEmpty else { return nil }
        return (field.stringValue, remember.state == .on)
    }
}

final class Delegate: NSObject, NSApplicationDelegate {
    let connection = Session(store: .standard)
    var item: NSStatusItem!
    var window: NSWindow!

    func applicationDidFinishLaunching(_ notification: Notification) {
        item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        item.button?.target = self
        item.button?.action = #selector(toggleWindow)
        connection.onChange = { [weak self] phase in self?.updateIcon(phase) }
        updateIcon(.idle)

        window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 452, height: 510),
                          styleMask: [.titled, .closable, .fullSizeContentView],
                          backing: .buffered, defer: false)
        window.title = "TunnelBar"
        window.titlebarAppearsTransparent = true
        window.titleVisibility = .hidden
        window.isReleasedWhenClosed = false
        window.isMovableByWindowBackground = true
        window.contentView = NSHostingView(rootView: Panel(session: connection))
        window.center()
        if !isLoginLaunch(NSAppleEventManager.shared().currentAppleEvent) {
            show()
        }
    }
    func updateIcon(_ phase: Session.Phase) {
        let symbol = phase == .online ? "link.circle.fill" : phase == .failed ? "exclamationmark.circle" : "link"
        item.button?.image = NSImage(systemSymbolName: symbol, accessibilityDescription: "TunnelBar")
        item.button?.toolTip = "TunnelBar · " + phase.title
    }
    @objc private func toggleWindow() {
        if window.isVisible {
            window.orderOut(nil)
        } else {
            show()
        }
    }

    private func show() {
        NSApp.activate(ignoringOtherApps: true)
        window.makeKeyAndOrderFront(nil)
    }
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        show()
        return true
    }
    func applicationWillTerminate(_ notification: Notification) { connection.stop() }
}

let app = NSApplication.shared
let delegate = Delegate()
app.setActivationPolicy(.accessory)
app.delegate = delegate
app.run()
