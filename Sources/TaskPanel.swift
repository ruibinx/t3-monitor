import SwiftUI

final class PanelContent<Content: View>: NSHostingView<Content> {
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
}

extension Phase {
    var symbol: String {
        switch self {
        case .approval: return "hand.raised.fill"
        case .waiting: return "questionmark.circle.fill"
        case .failed: return "exclamationmark.circle.fill"
        case .running: return "circle.dotted"
        case .completed: return "checkmark.circle.fill"
        }
    }

    var color: Color {
        switch self {
        case .approval, .waiting: return .orange
        case .failed: return .red
        case .running: return .blue
        case .completed: return .green
        }
    }
}

@MainActor
final class Monitor: ObservableObject {
    @Published var items: [ThreadItem] = []
    @Published var warning: String?
    @Published var folded = false
    @Published var loading = true

    var summary: String {
        if loading { return "正在连接…" }
        if items.isEmpty { return "暂无任务" }
        return Phase.allCases.compactMap { phase in
            let count = items.filter { $0.phase == phase }.count
            guard count > 0 else { return nil }
            return "\(phase.rawValue) \(count)"
        }.joined(separator: " · ")
    }

    var priorityPhase: Phase? {
        [.approval, .waiting, .failed, .completed, .running].first { phase in
            items.contains { $0.phase == phase }
        }
    }

    func listHeight(showProgress: Bool) -> CGFloat {
        if items.isEmpty { return 0 }
        let sections = Set(items.map(\.phase)).count
        if showProgress { return min(CGFloat(items.count * 60 + sections * 26 + 8), 420) }
        return min(CGFloat(items.count * 46 + sections * 26 + 8), 368)
    }

    var height: CGFloat {
        var height: CGFloat = 38
        if !folded { height += listHeight(showProgress: false) }
        if warning != nil { height += 28 }
        return height
    }

    func openT3Code() {
        openURL(NSWorkspace.shared.urlForApplication(withBundleIdentifier: "com.t3tools.t3code"))
    }

    func open(_ item: ThreadItem) {
        openURL(item.link)
    }

    private func openURL(_ url: URL?) {
        guard let url, NSWorkspace.shared.open(url) else {
            warning = "无法打开 T3 Code，请检查是否已安装"
            return
        }
    }
}

struct TaskPanel: View {
    @ObservedObject var monitor: Monitor
    let resetPosition: () -> Void

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 8) {
                Image(systemName: "circle.grid.2x2.fill").foregroundStyle(.secondary)
                Text("T3").font(.system(size: 13, weight: .semibold))
                if monitor.folded || monitor.items.isEmpty {
                    Text(monitor.summary).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                        .minimumScaleFactor(0.8)
                } else {
                    Text("任务").font(.system(size: 13, weight: .medium))
                }
                DragArea().frame(minWidth: 2, maxWidth: .infinity, maxHeight: .infinity)
                if !monitor.items.isEmpty {
                    Button { monitor.folded.toggle() } label: {
                        if monitor.folded { Image(systemName: "chevron.down") }
                        else { Image(systemName: "chevron.up") }
                    }.buttonStyle(.plain).accessibilityLabel("折叠或展开任务")
                }
                Menu {
                    Button("重置位置", action: resetPosition)
                    Divider()
                    Button("退出任务窗") { NSApp.terminate(nil) }
                } label: {
                    Image(systemName: "ellipsis")
                }.menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize().accessibilityLabel("更多")
            }.padding(.horizontal, 13).frame(height: 38)

            if let warning = monitor.warning {
                Label(warning, systemImage: "exclamationmark.triangle").font(.caption)
                    .foregroundStyle(.orange).frame(height: 28)
            }
            if !monitor.folded && !monitor.items.isEmpty {
                TaskList(monitor: monitor, showProgress: false, open: monitor.open)
            }
        }
        .frame(width: 318)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 14))
        .overlay(RoundedRectangle(cornerRadius: 14).strokeBorder(.quaternary))
    }
}

struct TrayDashboard: View {
    @ObservedObject var monitor: Monitor
    let panelVisible: Bool
    let islandMode: Bool
    let dismiss: () -> Void
    let toggleMode: () -> Void
    let togglePanel: () -> Void
    let resetPosition: () -> Void

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Label("T3 Monitor", systemImage: "circle.grid.2x2.fill").font(.headline)
                Spacer()
                Text("\(monitor.items.count) 个任务").font(.caption).foregroundStyle(.secondary)
            }.padding(.horizontal, 14).frame(height: 40)
            Divider()
            if let warning = monitor.warning {
                Label(warning, systemImage: "exclamationmark.triangle").font(.caption)
                    .foregroundStyle(.orange).padding(.vertical, 8)
            }
            if monitor.items.isEmpty {
                Text(monitor.summary).foregroundStyle(.secondary).frame(height: 64)
            } else {
                TaskList(monitor: monitor, showProgress: true) { item in
                    dismiss()
                    monitor.open(item)
                }
            }
            Divider()
            Toggle("灵动岛模式", isOn: Binding(get: { islandMode }, set: { _ in
                dismiss()
                toggleMode()
            }))
            .toggleStyle(.switch).controlSize(.small)
            .frame(maxWidth: .infinity, alignment: .leading).padding(.horizontal, 14).frame(height: 36)
            HStack(spacing: 16) {
                Button {
                    dismiss()
                    togglePanel()
                } label: {
                    if islandMode && panelVisible { Label("隐藏灵动岛", systemImage: "eye.slash") }
                    else if islandMode { Label("显示灵动岛", systemImage: "eye") }
                    else if panelVisible { Label("隐藏悬浮窗", systemImage: "eye.slash") }
                    else { Label("显示悬浮窗", systemImage: "eye") }
                }
                if !islandMode {
                    Button("重置位置") {
                        dismiss()
                        resetPosition()
                    }
                }
                Spacer()
                Button("退出") { NSApp.terminate(nil) }.help("退出 T3 Monitor")
            }.buttonStyle(.borderless).padding(.horizontal, 14).frame(height: 40)
        }.frame(width: 352).fixedSize(horizontal: false, vertical: true)
    }
}

struct TaskList: View {
    @ObservedObject var monitor: Monitor
    let showProgress: Bool
    let open: (ThreadItem) -> Void

    var body: some View {
        ScrollView {
            VStack(spacing: 0) {
                ForEach(Phase.allCases, id: \.self) { phase in
                    let rows = monitor.items.filter { $0.phase == phase }
                    if !rows.isEmpty {
                        HStack(spacing: 6) {
                            Text(phase.rawValue).fontWeight(.medium)
                            Text("\(rows.count)").monospacedDigit()
                            Rectangle().fill(.quaternary).frame(height: 1)
                        }.font(.caption).foregroundStyle(.secondary).frame(height: 26)
                            .padding(.horizontal, 7)
                        ForEach(rows) { item in
                            TaskRow(item: item, showProgress: showProgress) { open(item) }
                        }
                    }
                }
            }.padding(.horizontal, 7).padding(.bottom, 8)
        }.frame(height: monitor.listHeight(showProgress: showProgress)).scrollBounceBehavior(.basedOnSize)
    }
}

private struct DragArea: NSViewRepresentable {
    final class Handle: NSView {
        override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

        override func mouseDown(with event: NSEvent) {
            window?.performDrag(with: event)
        }
    }

    func makeNSView(context: Context) -> Handle { Handle() }
    func updateNSView(_ view: Handle, context: Context) {}
}

private struct TaskRow: View {
    let item: ThreadItem
    let showProgress: Bool
    let open: () -> Void
    @State private var hovered = false

    private var rowHeight: CGFloat {
        if showProgress { return 60 }
        return 46
    }

    var body: some View {
        Button(action: open) {
            HStack(spacing: 9) {
                Image(systemName: item.phase.symbol).foregroundStyle(item.phase.color).frame(width: 16)
                VStack(alignment: .leading, spacing: 2) {
                    Text(item.title).font(.system(size: 13, weight: .medium)).lineLimit(1)
                    if showProgress {
                        Text(item.progress).foregroundStyle(.secondary).font(.caption).lineLimit(2)
                            .multilineTextAlignment(.leading)
                    } else {
                        Text(item.project).foregroundStyle(.secondary).font(.caption).lineLimit(1)
                    }
                }
                Spacer(minLength: 4)
                Group {
                    if hovered { Image(systemName: "arrow.up.right") }
                    else if item.phase == .running || item.phase == .waiting || item.phase == .approval {
                        Text(item.timestamp, style: .timer)
                    }
                    else { Text(item.timestamp, style: .time) }
                }.font(.caption).monospacedDigit().foregroundStyle(.secondary).fixedSize()
            }
            .padding(.horizontal, 7).frame(height: rowHeight).contentShape(Rectangle())
            .background {
                if hovered { RoundedRectangle(cornerRadius: 8).fill(.quaternary) }
            }
        }.buttonStyle(.plain).onHover { hovered = $0 }
            .help("\(item.project) · \(item.title)")
    }
}
