import SwiftUI

private extension Phase {
    var light: Color {
        switch self {
        case .running: return Color(red: 0.44, green: 0.74, blue: 1)
        case .completed: return Color(red: 0.34, green: 0.92, blue: 0.63)
        case .approval, .waiting: return .orange
        case .failed: return .red
        }
    }
}

struct IslandLayout {
    var header: CGFloat = 30
    var compactWidth: CGFloat = 196
    var width: CGFloat = 346

    init(screen: NSScreen? = nil) {
        guard let screen else { return }
        header = max(header, screen.safeAreaInsets.top + 3)
        if let left = screen.auxiliaryTopLeftArea, let right = screen.auxiliaryTopRightArea,
           !left.isEmpty && !right.isEmpty {
            let notch = right.minX - left.maxX
            compactWidth = max(compactWidth, notch + 100)
            width = max(width, notch + 190)
        }
    }
}

private struct IslandLight: View {
    let shape: UnevenRoundedRectangle
    let phase: Phase
    let notifying: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var brightness = 1.0

    private var glowColor: Color {
        if phase == .running { return Color(red: 0.1, green: 0.52, blue: 1) }
        return phase.light
    }

    var body: some View {
        shape.fill(.black)
            .shadow(color: glowColor, radius: 5, y: 1)
            .shadow(color: glowColor.opacity(0.85), radius: 6 + 8 * brightness, y: 3)
            .opacity(brightness)
            .task {
                if !notifying && phase != .running { brightness = 0.55 }
                guard !reduceMotion else { return }
                switch phase {
                case .running:
                    withAnimation(.easeInOut(duration: 2.4).repeatForever(autoreverses: true)) {
                        brightness = 0.3
                    }
                case .approval, .waiting:
                    withAnimation(.easeInOut(duration: 0.85).repeatForever(autoreverses: true)) {
                        brightness = 0.28
                    }
                case .completed:
                    withAnimation(.easeOut(duration: 2.8)) { brightness = 0.5 }
                case .failed:
                    guard notifying else { return }
                    for _ in 0..<2 {
                        withAnimation(.easeInOut(duration: 0.22)) { brightness = 0.25 }
                        try? await Task.sleep(for: .milliseconds(230))
                        guard !Task.isCancelled else { return }
                        withAnimation(.easeInOut(duration: 0.22)) { brightness = 1 }
                        try? await Task.sleep(for: .milliseconds(230))
                        guard !Task.isCancelled else { return }
                    }
                }
            }
    }
}

struct IslandView: View {
    @ObservedObject var monitor: Monitor
    @ObservedObject var island: IslandController
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var animation: Animation? {
        if reduceMotion { return nil }
        return .spring(duration: 0.5, bounce: 0.23)
    }

    var body: some View {
        let size = island.size
        let shape = UnevenRoundedRectangle(bottomLeadingRadius: island.radius, bottomTrailingRadius: island.radius)
        VStack(spacing: 0) {
            Button(action: monitor.openT3Code) {
                header.frame(height: island.layout.header)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("打开 T3 Code")
            if let notice = island.notice {
                notification(notice).id(notice.timestamp)
            } else if island.hovered {
                if let warning = monitor.warning {
                    Text(warning).foregroundStyle(.orange).font(.caption).frame(height: 28)
                }
                if monitor.items.isEmpty {
                    Text(monitor.summary).foregroundStyle(.secondary).frame(height: 54)
                } else {
                    TaskList(monitor: monitor, showProgress: false, open: monitor.open)
                        .padding(.horizontal, 6)
                }
            }
        }
        .frame(width: size.width, height: size.height, alignment: .top)
        .background(.black)
        .clipShape(shape)
        .shadow(color: .black.opacity(0.22), radius: 8, y: 3)
        .background {
            if let phase = island.phase {
                IslandLight(shape: shape, phase: phase, notifying: island.notice != nil)
                    .id(phase).id(island.notice?.timestamp).id(reduceMotion)
                    .allowsHitTesting(false)
            }
        }
        .animation(animation, value: size)
        .onChange(of: size) { island.updatePointer() }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .environment(\.colorScheme, .dark)
    }

    private var header: some View {
        HStack {
            if island.notice != nil || island.hovered {
                Text("T3 Monitor")
                Spacer()
                if island.notice?.phase == .approval { Text("请处理") }
                else if island.notice != nil { Text("刚刚") }
                else { Text("\(monitor.items.count) 个任务") }
            } else if let phase = island.phase {
                if phase == .running {
                    Image(systemName: "waveform").foregroundStyle(phase.light)
                } else {
                    Image(systemName: phase.symbol).foregroundStyle(phase.light)
                }
                Spacer()
                let countedPhase: Phase = phase == .approval ? .approval : .running
                Text("\(monitor.items.filter { $0.phase == countedPhase }.count)")
                    .font(.system(size: 13, weight: .semibold)).monospacedDigit().foregroundStyle(.white)
            }
        }
        .font(.system(size: 12, weight: .medium)).foregroundStyle(.secondary)
        .lineLimit(1).padding(.horizontal, 17)
    }

    private func notification(_ item: ThreadItem) -> some View {
        Button { monitor.open(item) } label: {
            HStack(spacing: 13) {
                Image(systemName: item.phase.symbol).font(.system(size: 33)).foregroundStyle(item.phase.light)
                VStack(alignment: .leading, spacing: 4) {
                    Text(item.title).font(.system(size: 15, weight: .semibold))
                    Text(item.project).font(.system(size: 12)).foregroundStyle(.secondary)
                }
                Spacer(minLength: 4)
                Text(item.phase.rawValue).foregroundStyle(item.phase.light).fixedSize()
            }
            .lineLimit(1).padding(.horizontal, 20).frame(height: 60)
            .contentShape(Rectangle())
        }.buttonStyle(.plain)
    }
}
