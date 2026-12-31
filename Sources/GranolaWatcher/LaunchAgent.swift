/// Configures login startup and checks whether launchd can restart the app.
import Foundation
import os

actor LaunchAgent {
    static let appURL = URL(fileURLWithPath: "/Applications/GranolaWatcher.app", isDirectory: true)
    private let label = "com.0xernesto.granola-watcher"
    private var plist: URL {
        FileManager.default.homeDirectoryForCurrentUser.appending(path: "Library/LaunchAgents/\(label).plist")
    }

    var isEnabled: Bool {
        FileManager.default.fileExists(atPath: plist.path)
    }

    func isManagedByLaunchd() -> Bool {
        do {
            return try launchctl("print") == 0
        } catch {
            Logger().error("Could not run launchctl. \(error.localizedDescription, privacy: .public)")
            return false
        }
    }

    func setEnabled(_ enabled: Bool) throws {
        if enabled {
            let job: [String: Any] = [
                "Label": label,
                "ProgramArguments": [Self.appURL.appending(path: "Contents/MacOS/GranolaWatcher").path],
                "RunAtLoad": true,
                "KeepAlive": ["SuccessfulExit": false],
                "ThrottleInterval": 2,
                "EnvironmentVariables": ["PATH": "/opt/homebrew/bin:/usr/local/bin:/usr/bin:/bin"],
            ]
            let data = try PropertyListSerialization.data(fromPropertyList: job, format: .xml, options: 0)
            try FileManager.default.createDirectory(
                at: plist.deletingLastPathComponent(), withIntermediateDirectories: true
            )
            try data.write(to: plist, options: .atomic)
        } else if isEnabled {
            try FileManager.default.removeItem(at: plist)
        }

        // Loading or unloading the job here would start a second copy or stop this one.
        let command = enabled ? "enable" : "disable"
        let status = try launchctl(command)
        guard status == 0 else {
            throw NSError(domain: "launchctl", code: Int(status), userInfo: [
                NSLocalizedDescriptionKey: "launchctl \(command) exited with status \(status)."
            ])
        }
    }

    private func launchctl(_ command: String) throws -> Int32 {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/bin/launchctl")
        process.arguments = [command, "gui/\(getuid())/\(label)"]
        process.standardOutput = FileHandle.nullDevice
        process.standardError = FileHandle.nullDevice
        try process.run()
        process.waitUntilExit()
        return process.terminationStatus
    }
}
