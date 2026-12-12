import SwiftUI

struct RouteEditor: View {
    @Environment(\.dismiss) private var dismiss
    @ObservedObject var session: Session
    let original: Route?
    @State private var direction: Route.Direction
    @State private var name: String
    @State private var listener: String
    @State private var target: String
    @State private var confirmDelete = false

    init(session: Session, route: Route) {
        self.session = session
        original = route.listener == 0 ? nil : route
        _direction = State(initialValue: route.direction)
        _name = State(initialValue: route.name)
        _listener = State(initialValue: route.listener == 0 ? "" : String(route.listener))
        _target = State(initialValue: route.target == 0 ? "" : String(route.target))
    }

    private var candidate: Route {
        let label = name.trimmingCharacters(in: .whitespacesAndNewlines)
        return Route(name: label.isEmpty ? "TCP" : label,
                     listener: Int(listener) ?? 0, target: Int(target) ?? 0, direction: direction)
    }

    var body: some View {
        let issue = candidate.issue(in: session.routes, replacing: original, uuPort: session.port)
        VStack(alignment: .leading, spacing: 14) {
            Text(original == nil ? "添加映射" : "编辑映射").font(.title3.bold())
            Picker("转发方向", selection: $direction) {
                Text("反向  MacH → MacO").tag(Route.Direction.reverse)
                Text("正向  MacO → MacH").tag(Route.Direction.forward)
            }.pickerStyle(.segmented).labelsHidden()
            Grid(alignment: .leading, horizontalSpacing: 16, verticalSpacing: 12) {
                GridRow {
                    Text("名称")
                    TextField("选填，默认 TCP", text: $name)
                }
                GridRow {
                    Text("\(direction.source) 监听端口")
                    TextField("例如 18080", text: $listener)
                }
                GridRow {
                    Text("\(direction.destination) 目标端口")
                    TextField("例如 8080", text: $target)
                }
            }.textFieldStyle(.roundedBorder)
            Group {
                if let issue, !listener.isEmpty && !target.isEmpty {
                    Text(issue).foregroundStyle(.red)
                } else {
                    Text("仅转发两台 Mac 的 127.0.0.1 上的 TCP 端口。保存后下次连接生效。")
                        .foregroundStyle(.secondary)
                }
            }.font(.callout).frame(height: 38, alignment: .topLeading)
            HStack {
                if original != nil {
                    Button("删除映射", role: .destructive) { confirmDelete = true }
                        .alert("删除这条映射？", isPresented: $confirmDelete) {
                            Button("取消", role: .cancel) {}
                            Button("删除", role: .destructive) {
                                if let original { session.remove(original) }
                                dismiss()
                            }
                        } message: {
                            Text("当前连接不受影响。下次连接时将不再转发此端口。")
                        }
                }
                Spacer()
                Button("取消") { dismiss() }.keyboardShortcut(.cancelAction)
                Button("保存") {
                    if session.save(candidate, replacing: original) { dismiss() }
                }.keyboardShortcut(.defaultAction).disabled(issue != nil)
            }
        }.padding(22).frame(width: 376)
    }
}
