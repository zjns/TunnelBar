import AppKit
import ServiceManagement
import SwiftUI

func isLoginLaunch(_ event: NSAppleEventDescriptor?) -> Bool {
    guard let event, event.eventID == kAEOpenApplication else { return false }
    return event.paramDescriptor(forKeyword: keyAEPropData)?.enumCodeValue == keyAELaunchedAsLogInItem
        || event.paramDescriptor(forKeyword: keyAELaunchedAsLogInItem) != nil
}

struct LoginItemToggle: View {
    @State private var status = SMAppService.mainApp.status
    @State private var errorMessage: String?

    var body: some View {
        HStack {
            Toggle("登录时自动启动", isOn: Binding(
                get: { status == .enabled },
                set: changeRegistration
            ))
            .toggleStyle(.checkbox)
            .help("登录 macOS 后在菜单栏启动 TunnelBar，SSH 连接需手动建立。")
            if status == .requiresApproval {
                Button("前往系统设置批准") {
                    SMAppService.openSystemSettingsLoginItems()
                }.buttonStyle(.link)
            }
        }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            status = SMAppService.mainApp.status
        }
        .alert("无法更改登录项", isPresented: Binding(
            get: { errorMessage != nil }, set: { if !$0 { errorMessage = nil } }
        )) {
            Button("打开系统设置") { SMAppService.openSystemSettingsLoginItems() }
            Button("关闭", role: .cancel) {}
        } message: {
            Text(errorMessage ?? "")
        }
    }

    private func changeRegistration(_ enabled: Bool) {
        let service = SMAppService.mainApp
        defer { status = service.status }
        do {
            if enabled {
                if service.status == .requiresApproval {
                    SMAppService.openSystemSettingsLoginItems()
                } else if service.status != .enabled {
                    try service.register()
                }
            } else if service.status == .enabled {
                try service.unregister()
            }
        } catch {
            errorMessage = error.localizedDescription
        }
    }
}
