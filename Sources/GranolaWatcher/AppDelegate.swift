/// Coordinates Signal call detection, the menu bar, and release checks.
import AppKit
import os

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate, NSMenuDelegate {
    private let logger = Logger()
    private let reader = AudioProcessReader()
    private var detector = SignalCallDetector()
    private let banner = CallBanner()
    private let timestampStore = CallTimestampStore()
    private let launchAgent = LaunchAgent()
    private let updater = ReleaseUpdater()
    private var isPaused = false
    private var isChecking = false
    private var showUpdateResult = false
    private var hasDeferredUpdate = false

    private lazy var statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
    private lazy var menuBarIcon = makeMenuBarIcon()
    private lazy var activeCallIcon = makeActiveCallIcon()
    private let statusLine = NSMenuItem()
    private let versionLine = NSMenuItem()
    private let pauseItem = NSMenuItem()
    private let loginItem = NSMenuItem()
    private let saveTimestampsItem = NSMenuItem()
    private let openFolderItem = NSMenuItem()

    func applicationDidFinishLaunching(_ notification: Notification) {
        banner.onBannerRecord = timestampStore.record(at:)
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
        menu.minimumWidth = 250
        menu.delegate = self
        menu.autoenablesItems = false
        statusLine.isEnabled = false
        menu.addItem(statusLine)
        menu.addItem(.separator())

        let note = menu.addItem(
            withTitle: "New Granola Note", action: #selector(CallBanner.startGranolaNote), keyEquivalent: "n"
        )
        note.target = banner
        note.image = NSImage(systemSymbolName: "square.and.pencil", accessibilityDescription: nil)
        pauseItem.target = self
        pauseItem.action = #selector(toggleDetection)
        menu.addItem(pauseItem)
        menu.addItem(.separator())

        loginItem.title = "Launch at Login"
        loginItem.target = self
        loginItem.action = #selector(toggleLaunchAtLogin)
        menu.addItem(loginItem)

        saveTimestampsItem.title = "Save Call Timestamps"
        saveTimestampsItem.toolTip = "Save a UTC timestamp file when you click Record on a Signal call banner."
        saveTimestampsItem.target = self
        saveTimestampsItem.action = #selector(toggleCallTimestamps)
        menu.addItem(saveTimestampsItem)
        openFolderItem.title = "Open Timestamps Folder"
        openFolderItem.image = NSImage(systemSymbolName: "folder", accessibilityDescription: nil)
        openFolderItem.target = timestampStore
        openFolderItem.action = #selector(CallTimestampStore.openFolder)
        menu.addItem(openFolderItem)
        updateTimestampItems()

        let check = menu.addItem(
            withTitle: "Check for Updates", action: #selector(checkManually), keyEquivalent: ""
        )
        check.target = self
        check.image = NSImage(systemSymbolName: "arrow.triangle.2.circlepath", accessibilityDescription: nil)
        versionLine.isEnabled = false
        versionLine.title = "Version \(ReleaseUpdater.currentVersion)"
        menu.addItem(versionLine)
        menu.addItem(.separator())

        menu.addItem(
            withTitle: "Quit Granola Watcher", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q"
        ).target = NSApp
        statusItem.menu = menu
        updateStatus()
    }

    private func makeMenuBarIcon() -> NSImage? {
        let icon = Bundle.main.image(forResource: "MenuBarIcon")
            ?? NSImage(systemSymbolName: "waveform.circle", accessibilityDescription: nil)
        icon?.size = NSSize(width: 18, height: 18)
        icon?.isTemplate = true
        return icon
    }

    private func makeActiveCallIcon() -> NSImage? {
        guard let menuBarIcon else { return nil }
        let icon = NSImage(size: menuBarIcon.size, flipped: false) { bounds in
            guard let context = NSGraphicsContext.current?.cgContext else { return false }
            menuBarIcon.draw(in: bounds)
            let dot = NSRect(x: 13.5, y: 13.5, width: 4.5, height: 4.5)
            // Cut a transparent ring so the dot stays distinct on any menu bar.
            context.setBlendMode(.clear)
            context.fillEllipse(in: dot.insetBy(dx: -1, dy: -1))
            context.setBlendMode(.normal)
            context.setFillColor(NSColor.black.cgColor)
            context.fillEllipse(in: dot)
            return true
        }
        icon.isTemplate = true
        return icon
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
            statusLine.title = "Detection Paused"
            symbol = "pause.circle"
        } else if detector.isCallActive {
            statusLine.title = "Signal Call Active"
            symbol = "phone.fill"
        } else {
            statusLine.title = "Watching Signal"
            symbol = "waveform"
        }
        statusLine.image = NSImage(systemSymbolName: symbol, accessibilityDescription: nil)
        pauseItem.title = isPaused ? "Resume Detection" : "Pause Detection"
        pauseItem.image = NSImage(
            systemSymbolName: isPaused ? "play.circle" : "pause.circle", accessibilityDescription: nil
        )
        let button = statusItem.button
        button?.image = !isPaused && detector.isCallActive ? activeCallIcon : menuBarIcon
        button?.appearsDisabled = isPaused
        button?.setAccessibilityLabel(statusLine.title)
    }

    @objc private func checkManually() {
        versionLine.title = "Checking for Updates..."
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
                if showUpdateResult { versionLine.title = "Up to Date (v\(current))" }
            case .deferred:
                isChecking = false
                hasDeferredUpdate = true
                if showUpdateResult { versionLine.title = "Update Ready After Call" }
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

    private func updateTimestampItems() {
        let enabled = timestampStore.isEnabled
        saveTimestampsItem.state = enabled ? .on : .off
        openFolderItem.isHidden = !enabled
    }

    @objc private func toggleCallTimestamps() {
        timestampStore.isEnabled.toggle()
        updateTimestampItems()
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
