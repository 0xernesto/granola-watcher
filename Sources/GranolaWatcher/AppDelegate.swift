/// Coordinates Signal call detection, the menu bar, and release checks.
import AppKit
import os

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate, NSMenuDelegate {
    private let logger = Logger()
    private let reader = AudioProcessReader()
    private var detector = SignalCallDetector()
    private let banner = CallBanner()
    private let launchAgent = LaunchAgent()
    private let updater = ReleaseUpdater()
    private var isPaused = false
    private var isChecking = false
    private var showUpdateResult = false
    private var hasDeferredUpdate = false

    private lazy var statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
    private let statusLine = NSMenuItem()
    private let versionLine = NSMenuItem()
    private let pauseItem = NSMenuItem()
    private let loginItem = NSMenuItem()

    func applicationDidFinishLaunching(_ notification: Notification) {
        setUpMenu()
        let timer = Timer(timeInterval: 1, target: self, selector: #selector(poll), userInfo: nil, repeats: true)
        RunLoop.main.add(timer, forMode: .common)
        let updates = Timer(
            fireAt: Date(timeIntervalSinceNow: 15), interval: 6 * 60 * 60,
            target: self, selector: #selector(checkForUpdates), userInfo: nil, repeats: true
        )
        RunLoop.main.add(updates, forMode: .common)
    }

    private func setUpMenu() {
        let menu = NSMenu()
        menu.minimumWidth = 240
        menu.delegate = self
        menu.autoenablesItems = false
        statusLine.isEnabled = false
        menu.addItem(statusLine)
        versionLine.isEnabled = false
        versionLine.title = "Version \(ReleaseUpdater.currentVersion)"
        menu.addItem(versionLine)
        menu.addItem(.separator())
        pauseItem.target = self
        pauseItem.action = #selector(toggleDetection)
        menu.addItem(pauseItem)
        menu.addItem(
            withTitle: "Start Granola Note", action: #selector(CallBanner.startGranolaNote), keyEquivalent: ""
        ).target = banner
        menu.addItem(
            withTitle: "Check for Updates", action: #selector(checkManually), keyEquivalent: ""
        ).target = self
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
            case .promptToRecord:
                banner.promptToRecord()
            case .callEnded:
                banner.dismiss()
                if hasDeferredUpdate { checkForUpdates() }
            case .none:
                break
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
            banner.dismiss()
            detector.cancelPendingTransition()
        } else if !hasDeferredUpdate {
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

    @objc private func checkManually() {
        versionLine.title = "Checking for updates..."
        showUpdateResult = true
        checkForUpdates()
    }

    @objc private func checkForUpdates() {
        guard !isChecking else { return }
        isChecking = true
        Task {
            let result = await updater.check { !self.detector.isCallActive }
            hasDeferredUpdate = false
            switch result {
            case .upToDate(let current):
                if showUpdateResult { versionLine.title = "Up to date (v\(current))" }
            case .deferred:
                isChecking = false
                hasDeferredUpdate = true
                if showUpdateResult { versionLine.title = "Update ready after call" }
                if !detector.isCallActive { checkForUpdates() }
                return
            case .skippedOutsideApplications:
                if showUpdateResult { versionLine.title = "Install in /Applications to update" }
            case .failed(let message):
                if showUpdateResult { versionLine.title = message }
            case .updating(let tag):
                versionLine.title = "Updating to \(tag)..."
                do {
                    try await updater.relaunch(using: launchAgent)
                    NSApp.terminate(nil)
                } catch {
                    logger.error("Relaunch failed. \(error.localizedDescription, privacy: .public)")
                    versionLine.title = "Restart to finish updating"
                }
            }
            isChecking = false
            showUpdateResult = false
        }
    }

    func menuWillOpen(_ menu: NSMenu) {
        Task {
            loginItem.state = await launchAgent.isEnabled ? .on : .off
        }
    }

    @objc private func toggleLaunchAtLogin() {
        loginItem.isEnabled = false
        let enable = loginItem.state == .off
        Task {
            do {
                try await launchAgent.setEnabled(enable)
            } catch {
                logger.error("Could not change Launch at Login. \(error.localizedDescription, privacy: .public)")
            }
            loginItem.state = await launchAgent.isEnabled ? .on : .off
            loginItem.isEnabled = true
        }
    }
}
