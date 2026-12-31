/// Polls for Signal calls and keeps the menu bar and notifications in sync.
import AppKit
import ServiceManagement
import os

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate, NSMenuDelegate {
    private let logger = Logger()
    private let reader = AudioProcessReader()
    private var detector = SignalCallDetector()
    private let notifier = CallNotifier()
    private var isPaused = false

    private lazy var statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
    private let statusLine = NSMenuItem()
    private let pauseItem = NSMenuItem()
    private let loginItem = NSMenuItem()

    func applicationDidFinishLaunching(_ notification: Notification) {
        notifier.configure()
        setUpMenu()
        let timer = Timer(timeInterval: 1, target: self, selector: #selector(poll), userInfo: nil, repeats: true)
        RunLoop.main.add(timer, forMode: .common)
    }

    private func setUpMenu() {
        let menu = NSMenu()
        menu.delegate = self
        statusLine.isEnabled = false
        menu.addItem(statusLine)
        menu.addItem(.separator())
        pauseItem.target = self
        pauseItem.action = #selector(toggleDetection)
        menu.addItem(pauseItem)
        menu.addItem(
            withTitle: "Start Granola Note", action: #selector(CallNotifier.startGranolaNote), keyEquivalent: ""
        ).target = notifier
        loginItem.title = "Launch at Login"
        loginItem.target = self
        loginItem.action = #selector(toggleLaunchAtLogin)
        menu.addItem(loginItem)
        menu.addItem(.separator())
        menu.addItem(withTitle: "Quit", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        statusItem.menu = menu
        updateStatus()
    }

    @objc private func poll() {
        guard !isPaused else { return }
        do {
            let processes = try reader.read()
            let wasActive = detector.isCallActive
            switch detector.evaluate(processes: processes, at: Date()) {
            case .promptToRecord: notifier.promptToRecord()
            case .callEnded: notifier.clearPrompt()
            case .none: break
            }
            if wasActive != detector.isCallActive { updateStatus() }
        } catch {
            detector.cancelPendingTransition()
            logger.error("Core Audio process read failed. \(String(describing: error), privacy: .public)")
        }
    }

    @objc private func toggleDetection() {
        isPaused.toggle()
        if isPaused {
            notifier.clearPrompt()
        } else {
            detector.reset()
        }
        updateStatus()
    }

    private func updateStatus() {
        let symbol: String
        if isPaused {
            statusLine.title = "Paused"
            symbol = "pause.circle"
        } else if detector.isCallActive {
            statusLine.title = "Signal call active"
            symbol = "waveform.circle.fill"
        } else {
            statusLine.title = "Watching Signal"
            symbol = "waveform.circle"
        }
        pauseItem.title = isPaused ? "Resume Detection" : "Pause Detection"
        statusItem.button?.image = NSImage(systemSymbolName: symbol, accessibilityDescription: statusLine.title)
    }

    func menuWillOpen(_ menu: NSMenu) {
        loginItem.state = SMAppService.mainApp.status == .enabled ? .on : .off
    }

    @objc private func toggleLaunchAtLogin() {
        let service = SMAppService.mainApp
        do {
            switch service.status {
            case .enabled:
                try service.unregister()
            case .requiresApproval:
                SMAppService.openSystemSettingsLoginItems()
            default:
                try service.register()
            }
        } catch {
            logger.error("Could not change Launch at Login. \(error.localizedDescription, privacy: .public)")
        }
        loginItem.state = service.status == .enabled ? .on : .off
    }
}
