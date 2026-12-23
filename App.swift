import SwiftUI

final class Panel: NSPanel {
    init(level: Int) {
        super.init(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        self.level = NSWindow.Level(level)
        isOpaque = false; backgroundColor = .clear; hasShadow = false; hidesOnDeactivate = false; isMovable = false
        becomesKeyOnlyIfNeeded = true; animationBehavior = .none
        collectionBehavior = [.canJoinAllSpaces, .stationary, .ignoresCycle]
    }
    override var canBecomeKey: Bool { true }
    override func constrainFrameRect(_ r: NSRect, to: NSScreen?) -> NSRect { r }   // allow covering the menu bar
}
final class Host<V: View>: NSHostingView<V> {
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
}

final class Delegate: NSObject, NSApplicationDelegate {
    let m = Model()
    let main = Panel(level: 26)                                // just above the menu bar
    var monitor: Any?, layout = ""
    var stripH = 24.0, gap = 0.0, screen: NSScreen!

    func applicationDidFinishLaunching(_ n: Notification) {
        m.start(); place()
        NotificationCenter.default.addObserver(forName: NSApplication.didChangeScreenParametersNotification, object: nil, queue: .main) { [weak self] _ in
            DispatchQueue.main.asyncAfter(deadline: .now() + 1) { self?.layout = ""; self?.place() }
        }
        DistributedNotificationCenter.default().addObserver(forName: .init("notchstats.toggle"), object: nil, queue: .main) { [weak self] _ in self?.toggle() }
    }

    func place() {
        guard let s = NSScreen.screens.first else { return }      // the screen with the menu bar
        let key = "\(s.frame) \(s.safeAreaInsets.top)"
        guard key != layout else { return }
        layout = key; screen = s
        if let l = s.auxiliaryTopLeftArea, let r = s.auxiliaryTopRightArea {       // MacBook screen with a real notch
            stripH = s.safeAreaInsets.top; gap = s.frame.width - l.width - r.width
        } else { stripH = 24; gap = 0 }

        let host = Host(rootView: Root(m: m, stripH: stripH, gap: gap, toggle: { [weak self] in self?.toggle() },
                                       monitor: { [weak self] in self?.activityMonitor() }))
        host.sizingOptions = []
        main.contentView = host
        main.setFrame(m.expanded ? openFrame : closedFrame, display: true); main.orderFrontRegardless()
    }

    private var closedFrame: NSRect { frame(Size.side * 2 + gap, stripH) }
    private var openFrame: NSRect { frame(Size.open.width + Size.margin * 2, Size.open.height + Size.margin) }
    private func frame(_ w: Double, _ h: Double) -> NSRect {
        NSRect(x: (screen.frame.midX - w / 2).rounded(), y: screen.frame.maxY - h, width: w, height: h)
    }

    func toggle() { m.expanded ? close() : open() }

    func open() {
        guard !m.expanded else { return }
        m.setOpen(true)
        main.setFrame(openFrame, display: true)
        let still = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        withAnimation(still ? nil : .spring(response: 0.38, dampingFraction: 0.8)) { m.expanded = true }
        monitor = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown]) { [weak self] _ in self?.close() }
    }

    func close() {
        guard m.expanded else { return }
        if let monitor { NSEvent.removeMonitor(monitor) }; monitor = nil
        m.setOpen(false)
        let still = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        withAnimation(still ? nil : .spring(response: 0.32, dampingFraction: 0.92)) { m.expanded = false }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { if !self.m.expanded { self.main.setFrame(self.closedFrame, display: true) } }
    }

    func activityMonitor() {
        close()
        NSWorkspace.shared.openApplication(at: URL(fileURLWithPath: "/System/Applications/Utilities/Activity Monitor.app"), configuration: .init())
    }
}

@main struct Main {
    static func main() {
        let app = NSApplication.shared, d = Delegate()
        app.setActivationPolicy(.accessory); app.delegate = d
        withExtendedLifetime(d) { app.run() }
    }
}
