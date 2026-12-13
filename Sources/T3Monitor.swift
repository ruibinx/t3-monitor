import Combine
import SwiftUI

@main
@MainActor
final class T3Monitor: NSObject, NSApplicationDelegate, NSWindowDelegate {
    private let monitor = Monitor()
    private lazy var island = IslandController(monitor: monitor)
    @AppStorage("islandMode") private var islandMode = false
    private let panel = NSPanel(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel],
                                backing: .buffered, defer: false)
    private lazy var statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
    private let popover = NSPopover()
    private var refreshTask: Task<Void, Never>?
    private let positionKey = "panelTopLeft"
    private var resizing = false
    private var changes: AnyCancellable?

    static func main() {
        let application = NSApplication.shared
        let delegate = T3Monitor()
        application.delegate = delegate
        withExtendedLifetime(delegate) { application.run() }
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        panel.level = .floating
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle]
        panel.backgroundColor = .clear
        panel.isOpaque = false
        panel.hasShadow = true
        panel.hidesOnDeactivate = false
        panel.isMovableByWindowBackground = true
        panel.isReleasedWhenClosed = false
        let content = PanelContent(rootView: TaskPanel(monitor: monitor) { [weak self] in
            self?.resetPosition()
        })
        content.sizingOptions = []
        panel.contentView = content
        panel.delegate = self
        resize()
        if islandMode { island.show() }
        else { panel.orderFrontRegardless() }
        popover.behavior = .transient
        popover.animates = false
        statusItem.button?.target = self
        statusItem.button?.action = #selector(toggleDashboard)
        updateStatusItem()
        changes = monitor.objectWillChange.receive(on: RunLoop.main).sink { [weak self] in
            self?.resize()
            self?.updateStatusItem()
        }
        startRefreshing()
    }

    private func updateStatusItem() {
        guard let button = statusItem.button else { return }
        let label = "T3 Monitor · \(monitor.warning ?? monitor.summary)"
        button.toolTip = label
        button.setAccessibilityLabel(label)
        if let phase = monitor.priorityPhase {
            let config = NSImage.SymbolConfiguration(paletteColors: [NSColor(phase.color)])
            let symbol = NSImage(systemSymbolName: phase.symbol, accessibilityDescription: label)
            let image = symbol?.withSymbolConfiguration(config)
            image?.isTemplate = false
            button.image = image
        } else {
            button.image = NSImage(systemSymbolName: "circle.grid.2x2.fill", accessibilityDescription: label)
        }
        let running = monitor.items.filter { $0.phase == .running }.count
        button.title = ""
        if running > 0 { button.title = " \(running)" }
        button.imagePosition = .imageLeading
    }

    @objc private func toggleDashboard() {
        guard let button = statusItem.button else { return }
        if popover.isShown {
            popover.performClose(nil)
            return
        }
        let view = TrayDashboard(monitor: monitor, panelVisible: panel.isVisible || island.isVisible,
                                 islandMode: islandMode,
                                 dismiss: { [weak self] in self?.popover.performClose(nil) },
                                 toggleMode: { [weak self] in self?.toggleMode() },
                                 togglePanel: { [weak self] in self?.togglePanel() },
                                 resetPosition: { [weak self] in self?.resetPosition() })
        let controller = NSHostingController(rootView: view)
        controller.sizingOptions = [.preferredContentSize]
        popover.contentViewController = controller
        popover.show(relativeTo: button.bounds, of: button, preferredEdge: .minY)
        startRefreshing()
    }

    private func toggleMode() {
        islandMode.toggle()
        if islandMode {
            panel.orderOut(nil)
            island.show()
        } else {
            island.hide()
            resize()
            panel.orderFrontRegardless()
        }
    }

    private func togglePanel() {
        if islandMode {
            if island.isVisible { island.hide() }
            else { island.show() }
            return
        }
        if panel.isVisible {
            panel.orderOut(nil)
        } else {
            panel.orderFrontRegardless()
        }
    }

    private func resetPosition() {
        UserDefaults.standard.removeObject(forKey: positionKey)
        resize()
        if !panel.isVisible { togglePanel() }
    }

    private func startRefreshing() {
        refreshTask?.cancel()
        refreshTask = Task { await refresh() }
    }

    private func refresh() async {
        let manager = FileManager.default
        let home = ProcessInfo.processInfo.environment["T3CODE_HOME"]
            .map { URL(fileURLWithPath: $0) } ?? manager.homeDirectoryForCurrentUser.appending(path: ".t3")
        let store = ThreadStore(directory: home.appending(path: "userdata"))
        while !Task.isCancelled {
            do {
                let includeProgress = popover.isShown
                let items = try await Task.detached(priority: .utility) {
                    try store.snapshot(includeProgress: includeProgress)
                }.value
                guard !Task.isCancelled else { return }
                if monitor.items != items {
                    let previous = monitor.items
                    monitor.items = items
                    if islandMode { island.update(from: previous) }
                }
                if monitor.warning != nil { monitor.warning = nil }
            } catch {
                guard !Task.isCancelled else { return }
                if monitor.warning != error.localizedDescription { monitor.warning = error.localizedDescription }
            }
            if monitor.loading { monitor.loading = false }
            try? await Task.sleep(for: .seconds(2))
        }
    }

    func windowDidMove(_ notification: Notification) {
        guard !resizing else { return }
        let anchor = NSPoint(x: panel.frame.minX, y: panel.frame.maxY)
        UserDefaults.standard.set(NSStringFromPoint(anchor), forKey: positionKey)
    }

    func applicationDidChangeScreenParameters(_ notification: Notification) {
        if islandMode { island.reposition() }
        else { resize() }
    }

    private func resize() {
        guard !islandMode else { return }
        guard let main = NSScreen.main else { return }
        let width: CGFloat = 318
        let height = monitor.height
        var area = main.visibleFrame
        var point = NSPoint(x: area.maxX - width - 16, y: area.maxY - 16)
        if let saved = UserDefaults.standard.string(forKey: positionKey) {
            let origin = NSPointFromString(saved)
            if let screen = NSScreen.screens.first(where: { $0.frame.contains(origin) }) {
                area = screen.visibleFrame
                point = origin
            }
        }
        let left = max(area.minX, min(area.maxX - width, point.x))
        let bottom = max(area.minY, min(area.maxY, point.y) - height)
        let frame = NSRect(x: left, y: bottom, width: width, height: height)
        guard frame != panel.frame else { return }
        resizing = true
        panel.setFrame(frame, display: true)
        resizing = false
    }
}
