import AppKit
import SwiftUI

/// A menu bar item with a panel that hangs from it.
///
/// SwiftUI's MenuBarExtra window drifts away from the menu bar when its content gets shorter,
/// so this one keeps its top edge fixed and only ever grows or shrinks downwards.
@MainActor
final class MenuBarPanel: NSObject {
    private final class Panel: NSPanel {
        override var canBecomeKey: Bool { true }
        var onEscape: (() -> Void)?
        override func cancelOperation(_ sender: Any?) { onEscape?() }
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
    var frame: NSRect { panel.frame }

    init(content: some View, willOpen: @escaping () -> Void) {
        self.willOpen = willOpen
        super.init()

        let background = NSVisualEffectView()
        background.material = .popover
        background.state = .active
        background.wantsLayer = true
        background.layer?.cornerRadius = 14
        background.layer?.cornerCurve = .continuous
        background.layer?.masksToBounds = true

        let measured = content
            .fixedSize()
            .onGeometryChange(for: CGSize.self) { $0.size } action: { [weak self] in self?.resize($0) }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        let host = NSHostingView(rootView: measured)
        host.sizingOptions = []
        host.autoresizingMask = [.width, .height]
        background.addSubview(host)
        contentSize = NSHostingView(rootView: content.fixedSize()).fittingSize

        panel.contentView = background
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = true
        panel.level = .popUpMenu
        panel.isReleasedWhenClosed = false
        panel.hidesOnDeactivate = false
        // Menus appear at once and fade out.
        panel.animationBehavior = .none
        panel.collectionBehavior = [.moveToActiveSpace, .fullScreenAuxiliary, .ignoresCycle]
        panel.onEscape = { [weak self] in self?.close() }

        item.button?.target = self
        item.button?.action = #selector(toggle)
        item.button?.sendAction(on: [.leftMouseDown, .rightMouseDown])

        // The menu bar may have moved to another display or changed height.
        NotificationCenter.default.addObserver(self, selector: #selector(close),
                                               name: NSApplication.didChangeScreenParametersNotification, object: nil)
        // Like any menu, close when another app or desktop comes forward.
        for name in [NSWorkspace.didActivateApplicationNotification, NSWorkspace.activeSpaceDidChangeNotification] {
            NSWorkspace.shared.notificationCenter.addObserver(self, selector: #selector(close), name: name, object: nil)
        }
    }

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

    /// macOS reports a click on the icon twice: first as a click in another app, because the menu bar
    /// isn't part of this one, and then to the button.
    func clickedElsewhere() {
        let point = pointer()
        if let icon = item.button?.window?.frame {
            // A pointer pushed against the top of the screen is just past the icon's frame.
            let onIcon = point.x >= icon.minX && point.x <= icon.maxX && point.y >= icon.minY
            if onIcon { return }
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
        hide()
        item.button?.highlight(false)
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

    private func resize(_ size: CGSize) {
        guard size != contentSize, size.height > 0 else { return }
        contentSize = size
        if isOpen { place() }
    }

    /// Hangs the panel from the menu bar, lined up with the icon and kept on the screen.
    private func place() {
        guard let icon = item.button?.window?.frame, let screen = item.button?.window?.screen ?? .main else { return }
        let area = screen.visibleFrame.insetBy(dx: 8, dy: 0)
        let x = max(area.minX, min(icon.minX, area.maxX - contentSize.width))
        let top = icon.minY - 4
        panel.setFrame(NSRect(x: x, y: top - contentSize.height, width: contentSize.width, height: contentSize.height), display: true)
        panel.invalidateShadow()
    }
}
