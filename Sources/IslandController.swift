import SwiftUI

private extension ThreadItem {
    func matchesNotice(_ current: ThreadItem?) -> Bool {
        guard let current, current.phase == phase else { return false }
        if phase == .approval { return !approvalIDs.isDisjoint(with: current.approvalIDs) }
        return timestamp == current.timestamp
    }
}

struct IslandQueue {
    private let started = Date()
    private var pending: [ThreadItem] = []

    mutating func update(from previous: [ThreadItem], to items: [ThreadItem]) {
        let old = Dictionary(uniqueKeysWithValues: previous.map { ($0.id, $0) })
        let current = Dictionary(uniqueKeysWithValues: items.map { ($0.id, $0) })
        pending.removeAll { !$0.matchesNotice(current[$0.id]) }
        for item in items.reversed() {
            guard item.phase != .running else { continue }
            let last = old[item.id]
            if item.phase == .approval {
                // Requests can arrive and resolve between polls without a change of phase.
                var notice = item
                notice.approvalIDs.subtract(last?.approvalIDs ?? [])
                guard !notice.approvalIDs.isEmpty else { continue }
                if let index = pending.firstIndex(where: { $0.id == item.id }) {
                    let queued = pending.remove(at: index)
                    notice.approvalIDs.formUnion(queued.approvalIDs.intersection(item.approvalIDs))
                }
                pending.insert(notice, at: 0)
                continue
            }
            if item.matchesNotice(last) { continue }
            if item.timestamp < started {
                guard item.phase == .waiting, last?.phase == .running else { continue }
            }
            pending.append(item)
        }
    }

    mutating func next() -> ThreadItem? {
        if pending.isEmpty { return nil }
        return pending.removeFirst()
    }
}

@MainActor
final class IslandController: ObservableObject {
    @Published private(set) var layout = IslandLayout()
    @Published private(set) var hovered = false
    @Published private(set) var notice: ThreadItem?
    private let monitor: Monitor
    private let panel = NSPanel(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel],
                                backing: .buffered, defer: false)
    private var queue = IslandQueue()
    private var dismissal: Task<Void, Never>?
    private var mouseMonitors: [Any] = []

    init(monitor: Monitor) {
        self.monitor = monitor
        panel.level = NSWindow.Level(rawValue: NSWindow.Level.statusBar.rawValue + 1)
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
        panel.backgroundColor = .clear
        panel.isOpaque = false
        panel.hasShadow = false
        panel.hidesOnDeactivate = false
        panel.isMovable = false
        panel.acceptsMouseMovedEvents = true
        panel.ignoresMouseEvents = true
    }

    var isVisible: Bool { panel.isVisible }

    var phase: Phase? {
        if let notice { return notice.phase }
        if monitor.warning != nil { return .waiting }
        return [Phase.approval, .waiting, .failed, .running].first { phase in
            monitor.items.contains { $0.phase == phase }
        }
    }

    var radius: CGFloat {
        if hovered || notice != nil { return 25 }
        return 14
    }

    var size: CGSize {
        guard phase != nil else { return .zero }
        if notice != nil { return CGSize(width: layout.width, height: layout.header + 74) }
        if hovered {
            var height = layout.header + max(54, monitor.listHeight(showProgress: false))
            if monitor.warning != nil { height += 28 }
            return CGSize(width: layout.width, height: height)
        }
        return CGSize(width: layout.compactWidth, height: layout.header)
    }

    func show() {
        guard !isVisible else { return }
        queue = IslandQueue()
        reposition()
        let content = PanelContent(rootView: IslandView(monitor: monitor, island: self))
        content.sizingOptions = []
        content.safeAreaRegions = []
        panel.contentView = content
        panel.orderFrontRegardless()
        update(from: [])
        if let global = NSEvent.addGlobalMonitorForEvents(matching: .mouseMoved, handler: { [weak self] _ in
            self?.updatePointer()
        }) { mouseMonitors.append(global) }
        if let local = NSEvent.addLocalMonitorForEvents(matching: .mouseMoved, handler: { [weak self] event in
            self?.updatePointer()
            return event
        }) { mouseMonitors.append(local) }
        updatePointer()
    }

    func hide() {
        panel.orderOut(nil)
        panel.contentView = nil
        mouseMonitors.forEach { NSEvent.removeMonitor($0) }
        mouseMonitors.removeAll()
        dismissal?.cancel()
        notice = nil
        hovered = false
        panel.ignoresMouseEvents = true
    }

    func reposition() {
        guard let screen = NSScreen.screens.first else { return }
        layout = IslandLayout(screen: screen)
        let width = layout.width + 96
        let height = layout.header + 448
        panel.setFrame(NSRect(x: screen.frame.midX - width / 2, y: screen.frame.maxY - height,
                              width: width, height: height), display: true)
        updatePointer()
    }

    func update(from previous: [ThreadItem]) {
        guard isVisible else { return }
        queue.update(from: previous, to: monitor.items)
        guard let notice else { return advance() }
        if (notice.phase == .waiting || notice.phase == .approval) &&
            !notice.matchesNotice(monitor.items.first { $0.id == notice.id }) {
            advance()
        }
    }

    private func advance() {
        dismissal?.cancel()
        notice = queue.next()
        updatePointer()
        guard notice != nil else { return }
        dismissal = Task { [weak self] in
            try? await Task.sleep(for: .seconds(3))
            guard !Task.isCancelled else { return }
            self?.advance()
        }
    }

    func updatePointer() {
        guard isVisible else { return }
        let point = NSEvent.mouseLocation
        let horizontal = abs(point.x - panel.frame.midX)
        let vertical = panel.frame.maxY - point.y
        if !hovered && (horizontal > layout.width / 2 || vertical < 0 || vertical > layout.header + 74) { return }
        let area = size
        let inside = area != .zero && horizontal <= area.width / 2 && vertical >= 0 && vertical <= area.height
        guard inside != hovered else { return }
        panel.ignoresMouseEvents = !inside
        hovered = inside
    }
}
