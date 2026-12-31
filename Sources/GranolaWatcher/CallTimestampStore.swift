/// Saves opt-in Signal call timestamps for external automations.
import AppKit
import os

@MainActor
final class CallTimestampStore {
    private let logger = Logger()
    private let settingKey = "saveCallTimestamps"

    var isEnabled: Bool {
        get { UserDefaults.standard.bool(forKey: settingKey) }
        set { UserDefaults.standard.set(newValue, forKey: settingKey) }
    }

    var directoryURL: URL {
        URL.applicationSupportDirectory.appending(path: "GranolaWatcher/Pending", directoryHint: .isDirectory)
    }

    func record(at date: Date) {
        guard isEnabled else { return }
        do {
            try createDirectory()
            let filename = date.formatted(Date.ISO8601FormatStyle(dateSeparator: .omitted, timeSeparator: .omitted))
            let timestamp = Data((date.ISO8601Format() + "\n").utf8)
            try timestamp.write(to: directoryURL.appending(path: filename), options: .withoutOverwriting)
        } catch {
            logger.error("Could not save call timestamp. \(error.localizedDescription)")
        }
    }

    @objc func openFolder() {
        guard isEnabled else { return }
        do {
            try createDirectory()
            if !NSWorkspace.shared.open(directoryURL) {
                logger.error("Could not open the timestamps folder.")
            }
        } catch {
            logger.error("Could not create the timestamps folder. \(error.localizedDescription)")
        }
    }

    private func createDirectory() throws {
        try FileManager.default.createDirectory(at: directoryURL, withIntermediateDirectories: true)
    }
}
