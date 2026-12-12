import SwiftUI

extension Session.Phase {
    var title: String {
        switch self {
        case .idle: return "未连接"
        case .starting: return "连接中"
        case .online: return "已连接"
        case .stopping: return "断开中"
        case .failed: return "连接失败"
        }
    }
    var tint: Color {
        switch self {
        case .idle: return .secondary
        case .starting, .stopping: return .orange
        case .online: return .green
        case .failed: return .red
        }
    }
    var action: String {
        switch self {
        case .idle: return "建立连接"
        case .starting: return "取消连接"
        case .online: return "断开连接"
        case .stopping: return "正在断开"
        case .failed: return "重新连接"
        }
    }
}

struct Panel: View {
    @ObservedObject var session: Session
    @State private var copied: Route.ID?
    @State private var editing: Route?
    @State private var editingConnection = false
    private let ink = Color(red: 0.07, green: 0.34, blue: 0.82)
    private var online: Bool { session.phase == .online }

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Image(systemName: "link").font(.system(size: 16, weight: .bold)).foregroundStyle(.blue)
                Text("TunnelBar").font(.system(size: 17, weight: .semibold, design: .rounded))
                Spacer()
                Circle().fill(session.phase.tint).frame(width: 8, height: 8)
                Text(session.phase.title).font(.callout.weight(.medium))
            }
            .padding(.bottom, 18)
            HStack(spacing: 12) {
                endpoint("MacH", "家用电脑")
                VStack(spacing: 6) {
                    Text("SSH").font(.caption.weight(.semibold))
                    HStack(spacing: 3) {
                        Image(systemName: "chevron.left").font(.caption.bold())
                        Rectangle().frame(height: 1)
                        Image(systemName: online ? "lock.fill" : "lock.open").font(.callout)
                        Rectangle().frame(height: 1)
                        Image(systemName: "chevron.right").font(.caption.bold())
                    }
                    Text("双向转发").font(.caption2)
                }.foregroundStyle(online ? Color.green : Color.secondary)
                endpoint("MacO", "办公电脑")
            }
            .padding(.bottom, 16)
            HStack {
                Text("端口映射").font(.headline)
                Spacer()
                Button {
                    editing = Route(name: "", listener: 0, target: 0)
                } label: {
                    Label("添加映射", systemImage: "plus")
                }.buttonStyle(.borderless)
            }.padding(.bottom, 8)
            ScrollView {
                VStack(spacing: 0) {
                    ForEach(session.routes) { route in
                        if route.id != session.routes.first?.id { Divider().padding(.horizontal, 12) }
                        row(route)
                    }
                }
            }
            .scrollBounceBehavior(.basedOnSize)
            .frame(height: CGFloat(min(5, session.routes.count)) * 45)
            .background(.background.opacity(0.65), in: RoundedRectangle(cornerRadius: 12))
            .overlay(RoundedRectangle(cornerRadius: 12).stroke(Color.secondary.opacity(0.15)))
            Text(session.pending ? "设置已保存，下次连接生效。当前连接保持不变。" : session.message).font(.callout).foregroundStyle(session.phase == .failed ? Color.red : Color.secondary)
                .frame(maxWidth: .infinity, minHeight: 54, alignment: .leading).lineLimit(3)
                .textSelection(.enabled)
            Button { session.toggle() } label: {
                HStack(spacing: 7) {
                    Image(systemName: online || session.phase == .starting ? "stop.fill" : "bolt.fill")
                    Text(session.phase.action).fontWeight(.semibold)
                }.frame(maxWidth: .infinity).frame(height: 38)
                .foregroundStyle(.white)
                .background(online ? Color.red : ink, in: RoundedRectangle(cornerRadius: 10))
                .contentShape(Rectangle())
            }.buttonStyle(.plain).disabled(session.phase == .stopping)
            HStack {
                LoginItemToggle()
                Spacer()
                Button {
                    editingConnection = true
                } label: {
                    HStack(spacing: 4) {
                        Text("\(session.activeTunnel?.login ?? session.login)@MacH  ·  UU \(String(session.activeTunnel?.port ?? session.port))")
                            .font(.caption.monospaced()).lineLimit(1).truncationMode(.middle)
                        Image(systemName: "pencil")
                    }
                }.buttonStyle(.plain).help("编辑 MacH 用户名和 UU 本地端口")
                Divider().frame(height: 12)
                Button("退出") { NSApp.terminate(nil) }
                    .buttonStyle(.plain).help("退出并断开本应用建立的隧道")
            }.foregroundStyle(.secondary).padding(.top, 14)
        }
        .padding(.horizontal, 24).padding(.top, 34).padding(.bottom, 18)
        .frame(width: 452)
        .background(LinearGradient(colors: [Color.blue.opacity(0.085), Color.clear], startPoint: .topLeading, endPoint: .bottom))
        .ignoresSafeArea()
        .sheet(isPresented: $editingConnection) {
            ConnectionEditor(session: session)
        }
        .sheet(item: $editing) { route in
            RouteEditor(session: session, route: route)
        }
    }

    func row(_ route: Route) -> some View {
        let custom = session.extra.contains(route)
        let live = session.confirmed.contains(route.id) && session.active.contains { $0.arguments == route.arguments }
        return HStack(spacing: 10) {
            Image(systemName: custom ? "arrow.left.arrow.right" : route == .mac ? "terminal" : "iphone")
                .foregroundStyle(.blue).frame(width: 20)
            Text(route.name).font(.system(size: 13, weight: .semibold))
                .lineLimit(1).frame(maxWidth: .infinity, alignment: .leading).help(route.name)
            Text("\(route.direction.source):\(String(route.listener)) → \(route.direction.destination):\(String(route.target))")
                .font(.system(size: 12, design: .monospaced))
                .frame(width: 174, alignment: .leading)
            Circle().fill(live ? Color.green : Color.secondary.opacity(0.4))
                .frame(width: 6, height: 6).help(live ? "已建立转发" : "尚未建立转发")
            Button {
                NSPasteboard.general.clearContents()
                NSPasteboard.general.setString(route.command, forType: .string)
                copied = route.id
                DispatchQueue.main.asyncAfter(deadline: .now() + 1.6) {
                    if copied == route.id { copied = nil }
                }
            } label: {
                Image(systemName: copied == route.id ? "checkmark" : "doc.on.doc")
                    .frame(width: 22, height: 26)
            }.buttonStyle(.plain).help("复制到 " + route.direction.source + " 使用  " + route.command)
            if custom {
                Button { editing = route } label: {
                    Image(systemName: "pencil").frame(width: 22, height: 26)
                }.buttonStyle(.plain).help("编辑映射")
            } else {
                Color.clear.frame(width: 22, height: 26)
            }
        }.padding(.horizontal, 14).frame(height: 44)
    }

    func endpoint(_ name: String, _ role: String) -> some View {
        VStack(spacing: 3) {
            Image(systemName: "laptopcomputer").font(.system(size: 28)).foregroundStyle(.blue)
            Text(name).font(.system(size: 15, weight: .semibold, design: .rounded))
            Text(role).font(.caption).foregroundStyle(.secondary)
        }.frame(width: 94)
    }
}

private struct ConnectionEditor: View {
    @Environment(\.dismiss) private var dismiss
    let session: Session
    @State private var loginDraft: String
    @State private var portDraft: String
    @State private var confirmForget = false
    @State private var passwordNotice: String?

    init(session: Session) {
        self.session = session
        _loginDraft = State(initialValue: session.login)
        _portDraft = State(initialValue: String(session.port))
    }

    var body: some View {
        let name = loginDraft.trimmingCharacters(in: .whitespacesAndNewlines)
        let port = Int(portDraft.trimmingCharacters(in: .whitespacesAndNewlines)) ?? 0
        let validLogin = Tunnel.validLogin(name)
        let validPort = Tunnel.validPorts.contains(port)
        let conflict = session.conflictsWithUU(port)
        VStack(alignment: .leading, spacing: 14) {
            Text("连接设置").font(.title3.bold())
            Grid(alignment: .leading, horizontalSpacing: 12, verticalSpacing: 12) {
                GridRow {
                    Text("MacH 用户名")
                    TextField("MacH 账户短名称", text: $loginDraft)
                }
                GridRow {
                    Text("UU 本地端口")
                    TextField(String(Tunnel.defaultPort), text: $portDraft)
                }
            }.textFieldStyle(.roundedBorder)
            if !validLogin {
                Text("请填写账户短名称，不含空格或 @，不能以 - 开头。").foregroundStyle(.red)
            } else if !validPort {
                Text("端口必须是 1 到 65535 之间的整数。").foregroundStyle(.red)
            } else if conflict {
                Text("这个端口已用于 MacO 正向转发，请更换 UU 端口。").foregroundStyle(.red)
            } else {
                Text("端口应与 MacO 上 UU 映射的本地端口一致。保存后下次连接生效。")
                    .foregroundStyle(.secondary)
            }
            HStack {
                Button("忘记密码…") { confirmForget = true }
                    .disabled(!validLogin || !validPort || session.phase == .starting)
                    .alert("忘记已保存的密码？", isPresented: $confirmForget) {
                        Button("取消", role: .cancel) {}
                        Button("忘记密码", role: .destructive) {
                            do {
                                try LoginPassword(login: name, port: port).forget()
                                passwordNotice = "此账户和端口已无保存的密码。"
                            } catch {
                                passwordNotice = "无法移除密码，请检查钥匙串权限。"
                            }
                        }
                    } message: {
                        Text("从本机钥匙串移除 \(name)@MacH 在 UU 端口 \(String(port)) 的密码。此操作立即生效，不会断开当前连接。")
                    }
                if let passwordNotice { Text(passwordNotice).font(.caption) }
            }
            .onChange(of: loginDraft) { passwordNotice = nil }
            .onChange(of: portDraft) { passwordNotice = nil }
            HStack {
                Button("恢复默认") {
                    loginDraft = NSUserName()
                    portDraft = String(Tunnel.defaultPort)
                }
                Spacer()
                Button("取消") { dismiss() }.keyboardShortcut(.cancelAction)
                Button("保存") {
                    session.saveConnection(login: name, port: port)
                    dismiss()
                }.keyboardShortcut(.defaultAction).disabled(!validLogin || !validPort || conflict)
            }
        }.padding(22).frame(width: 380)
    }
}
