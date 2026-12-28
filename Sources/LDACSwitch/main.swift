import AppKit
import Combine
import LDACSwitchKit
import SwiftUI

final class AppDelegate: NSObject, NSApplicationDelegate {
    @MainActor static let controller = Controller()
    @MainActor static let loginItem = LoginItem()

    private var menuBar: MenuBarPanel?
    private var updates: AnyCancellable?

    func applicationDidFinishLaunching(_ notification: Notification) {
        let controller = Self.controller
        menuBar = MenuBarPanel(content: ControllerPanel(controller: controller, loginItem: Self.loginItem)) {
            controller.refreshHeadphones()
            Self.loginItem.refresh()
        }
        updates = controller.$status.sink { [weak self] in self?.showInMenuBar($0) }
        if CommandLine.arguments.contains("--open-at-login") { Self.loginItem.set(true) }
        // Opening the app with --start turns LDAC on right away.
        if CommandLine.arguments.contains("--start") { Self.controller.start() }
    }

    @MainActor private func showInMenuBar(_ status: StreamStatus) {
        guard let button = menuBar?.item.button else { return }
        let image = status.isOn ? MenuBarIcon.on : MenuBarIcon.off
        let title = MenuBarIcon.title(kbps: status.kbps)
        // The status changes many times a second. Touch the menu bar only when it should look different.
        guard button.image !== image || button.title != title else { return }
        button.imagePosition = .imageLeading
        button.font = .monospacedDigitSystemFont(ofSize: NSFont.systemFontSize, weight: .regular)
        button.image = image
        button.title = title
        button.setAccessibilityLabel("SqueezeJam, \(status.isOn ? "on" : "off")")
    }

    // Give the headphones back to macOS before quitting.
    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        let controller = Self.controller
        guard controller.status.isOn || controller.status.isBusy else { return .terminateNow }
        Task { @MainActor in
            await controller.stopAndWait()
            sender.reply(toApplicationShouldTerminate: true)
        }
        return .terminateLater
    }
}

struct ControllerPanel: View {
    @ObservedObject var controller: Controller
    @ObservedObject var loginItem: LoginItem

    var body: some View {
        PanelView(status: controller.status, headphones: controller.headphones,
                  selection: $controller.selection, quality: $controller.quality,
                  showsBitrate: $controller.showsBitrate,
                  opensAtLogin: Binding(get: { loginItem.isOn }, set: loginItem.set),
                  toggle: controller.toggle, setVolume: controller.setVolume,
                  openAudioSettings: controller.openAudioSettings,
                  quit: { NSApp.terminate(nil) })
    }
}

// Writing to a btpipe that has just exited must not end the app.
signal(SIGPIPE, SIG_IGN)
let app = NSApplication.shared
let delegate = AppDelegate()
app.delegate = delegate
app.run()
