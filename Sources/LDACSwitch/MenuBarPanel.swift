import AppKit
import SwiftUI

/// A menu bar item with a panel that hangs from it.
///
/// SwiftUI's MenuBarExtra window drifts away from the menu bar when its content gets shorter. This window
/// never changes size while it's open: it is taller than the panel, clear, and the content draws its own
/// background, so the two always move together.
@MainActor
final class MenuBarPanel: NSObject {
    private final class Panel: NSPanel {
        override var canBecomeKey: Bool { true }
        var onEscape: (() -> Void)?
        override func cancelOperation(_ sender: Any?) { onEscape?() }
        /// The part with something in it.
        var visibleArea = NSRect.zero
        var onClickBeside: (() -> Void)?
        override func sendEvent(_ event: NSEvent) {
            let isClick = event.type == .leftMouseDown || event.type == .rightMouseDown
            if isClick, !visibleArea.contains(event.locationInWindow) { onClickBeside?() } else { super.sendEvent(event) }
        }
    }

    let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
    private let panel = Panel(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: true)
    private let willOpen: () -> Void
    private var contentSize = CGSize.zero
    private var outsideClicks: Any?
    /// Where and when a click outside the panel last closed it.
    private var closingClick: (point: NSPoint, time: TimeInterval)?
    /// Replaced in tests.
    var pointer: () -> NSPoint = { NSEvent.mouseLocation }

    private(set) var isOpen = false
    /// The visible part of the panel, on the screen.
    var frame: NSRect { panel.convertToScreen(panel.visibleArea) }

    /// Space between the menu bar and the panel, the same as for a menu.
    private static let gap: CGFloat = 1
    /// How far the panel starts to the left of the icon, the same as for a menu.
    private static let overhang: CGFloat = 5
    /// Room beside and below the panel for its shadow.
    private static let shadowRoom: CGFloat = 40
    /// Taller than the panel ever gets.
    private static let windowHeight: CGFloat = 560

    init(content: some View, willOpen: @escaping () -> Void) {
        self.willOpen = willOpen
        super.init()

        let hanging = content
            .fixedSize()
            .onGeometryChange(for: CGSize.self) { $0.size } action: { [weak self] in self?.resized(to: $0) }
            .padding(.top, Self.gap)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        let host = NSHostingView(rootView: hanging)
        host.sizingOptions = []
        contentSize = NSHostingView(rootView: content.fixedSize()).fittingSize

        panel.contentView = host
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = false
        panel.level = .popUpMenu
        panel.isReleasedWhenClosed = false
        panel.hidesOnDeactivate = false
        // Menus appear at once and fade out.
        panel.animationBehavior = .none
        panel.collectionBehavior = [.moveToActiveSpace, .fullScreenAuxiliary, .ignoresCycle]
        panel.onEscape = { [weak self] in self?.close() }
        panel.onClickBeside = { [weak self] in self?.close() }

        if #available(macOS 27, *) {
            // The menu bar says when to open and close, and keeps the icon highlighted in between.
            item.expandedInterfaceDelegate = self
        } else {
            item.button?.target = self
            item.button?.action = #selector(toggle)
            item.button?.sendAction(on: [.leftMouseDown, .rightMouseDown])
        }

        // The menu bar may have moved to another display or changed height.
        NotificationCenter.default.addObserver(self, selector: #selector(close),
                                               name: NSApplication.didChangeScreenParametersNotification, object: nil)
        // Like any menu, close when another app or desktop comes forward.
        for name in [NSWorkspace.didActivateApplicationNotification, NSWorkspace.activeSpaceDidChangeNotification] {
            NSWorkspace.shared.notificationCenter.addObserver(self, selector: #selector(close), name: name, object: nil)
        }
    }

    /// Before macOS 27, the icon is a plain button and its highlight is up to us.
    @objc private func toggle() {
        if isOpen {
            close()
        } else if !isSameClickThatClosed() {
            show()
        }
        closingClick = nil
        // The button clears its own highlight when the mouse is released. The default run loop mode
        // is paused while the button follows the mouse, so this runs right after that.
        RunLoop.main.perform(inModes: [.default]) { [weak self] in
            MainActor.assumeIsolated { self?.updateHighlight() }
        }
        // macOS can also deliver the release separately, a moment later.
        for delay in [0.1, 0.3] {
            DispatchQueue.main.asyncAfter(deadline: .now() + delay) { [weak self] in self?.updateHighlight() }
        }
    }

    private func updateHighlight() { item.button?.highlight(isOpen) }

    /// The menu bar isn't part of this app, so a click on the icon arrives here too. Before macOS 27 the
    /// button gets it as well, and closes the panel. Since then, this is the only sign of it while the
    /// panel is open.
    func clickedElsewhere() {
        let point = pointer()
        if let icon = item.button?.window?.frame {
            // A pointer pushed against the top of the screen is just past the icon's frame, and the
            // highlight is a little wider than it.
            let onIcon = point.x >= icon.minX - 3 && point.x <= icon.maxX + 3 && point.y >= icon.minY
            if #unavailable(macOS 27), onIcon { return }
        }
        closingClick = (point, ProcessInfo.processInfo.systemUptime)
        close()
    }

    /// Keeps one click from closing the panel and opening it again.
    private func isSameClickThatClosed() -> Bool {
        guard let closingClick, ProcessInfo.processInfo.systemUptime - closingClick.time < 0.5 else { return false }
        let point = pointer()
        return hypot(point.x - closingClick.point.x, point.y - closingClick.point.y) < 4
    }

    @objc func close() {
        if #available(macOS 27, *) {
            // The menu bar answers by calling `statusItemDidEndExpandedInterfaceSession`.
            item.expandedInterfaceSession?.cancel()
        } else {
            hide()
            item.button?.highlight(false)
        }
    }

    private func show() {
        guard !isOpen else { return }
        isOpen = true
        willOpen()
        place()
        panel.alphaValue = 1
        panel.makeKeyAndOrderFront(nil)
        outsideClicks = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown]) { [weak self] _ in
            MainActor.assumeIsolated { self?.clickedElsewhere() }
        }
    }

    private func hide() {
        guard isOpen else { return }
        isOpen = false
        if let outsideClicks { NSEvent.removeMonitor(outsideClicks) }
        outsideClicks = nil
        NSAnimationContext.runAnimationGroup { context in
            context.duration = 0.15
            panel.animator().alphaValue = 0
        } completionHandler: {
            MainActor.assumeIsolated {
                // It may have been opened again during the fade.
                if self.isOpen { self.panel.alphaValue = 1 } else { self.panel.orderOut(nil) }
            }
        }
    }

    private func resized(to size: CGSize) {
        guard size.height > 0 else { return }
        contentSize = size
        updateVisibleArea()
    }

    private func updateVisibleArea() {
        panel.visibleArea = NSRect(x: Self.shadowRoom, y: panel.frame.height - Self.gap - contentSize.height,
                                   width: contentSize.width, height: contentSize.height)
    }

    /// Hangs the panel from the menu bar, lined up with the icon and kept on the screen.
    private func place() {
        guard let icon = item.button?.window?.frame, let screen = item.button?.window?.screen ?? .main else { return }
        let area = screen.visibleFrame.insetBy(dx: 8, dy: 0)
        let x = max(area.minX, min(icon.minX - Self.overhang, area.maxX - contentSize.width))
        // The window reaches up to the menu bar, and its content starts a little below that.
        panel.setFrame(NSRect(x: x - Self.shadowRoom, y: icon.minY - Self.windowHeight,
                              width: contentSize.width + 2 * Self.shadowRoom, height: Self.windowHeight), display: true)
        updateVisibleArea()
    }
}

@available(macOS 27, *)
extension MenuBarPanel: @preconcurrency NSStatusItemExpandedInterfaceDelegate {
    func statusItem(_ statusItem: NSStatusItem, didBegin session: NSStatusItemExpandedInterfaceSession) {
        show()
    }

    func statusItemDidEndExpandedInterfaceSession(_ statusItem: NSStatusItem, animated: Bool) {
        hide()
    }
}
