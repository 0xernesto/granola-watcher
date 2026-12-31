/// Checks GitHub Releases and replaces the installed app after verification.
import AppKit
import CryptoKit
import os

struct SemanticVersion: Comparable, Sendable {
    private let components: [Int]

    init?(_ tag: String) {
        let version = tag.hasPrefix("v") ? tag.dropFirst() : tag[...]
        let parts = version.split(separator: ".", omittingEmptySubsequences: false)
        guard parts.count == 3 else { return nil }
        var numbers: [Int] = []
        for part in parts {
            guard let number = Int(part), number >= 0, String(number) == part else { return nil }
            numbers.append(number)
        }
        components = numbers
    }

    static func < (lhs: Self, rhs: Self) -> Bool {
        lhs.components.lexicographicallyPrecedes(rhs.components)
    }
}

enum UpdateResult: Equatable, Sendable {
    case upToDate(String)
    case updating(String)
    case deferred(String)
    case skippedOutsideApplications
    case failed(String)
}

actor ReleaseUpdater {
    static let currentVersion = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "0.0.0"
    private let latestReleaseURL = URL(string: "https://api.github.com/repos/0xernesto/granola-watcher/releases/latest")!
    private let archiveName = "GranolaWatcher-arm64.zip"
    private let files = FileManager.default
    private let logger = Logger()

    private struct UpdateError: LocalizedError {
        let message: String
        var errorDescription: String? { message }
    }

    private struct Release: Decodable {
        struct Asset: Decodable {
            let name: String
            let downloadURL: URL

            enum CodingKeys: String, CodingKey {
                case name
                case downloadURL = "browser_download_url"
            }
        }

        let tag: String
        let assets: [Asset]

        enum CodingKeys: String, CodingKey {
            case tag = "tag_name"
            case assets
        }

        func url(for name: String) throws -> URL {
            guard let asset = assets.first(where: { $0.name == name }) else {
                throw UpdateError(message: "Missing release asset \(name)")
            }
            return asset.downloadURL
        }
    }

    func check(canInstallNow: @MainActor @Sendable () -> Bool) async -> UpdateResult {
        do {
            let data = try await fetch(latestReleaseURL, accepting: "application/vnd.github+json")
            let release = try JSONDecoder().decode(Release.self, from: data)
            let tag = release.tag
            guard let latest = SemanticVersion(tag), let current = SemanticVersion(Self.currentVersion) else {
                throw UpdateError(message: "Invalid release version")
            }
            guard latest > current else { return .upToDate(Self.currentVersion) }
            guard Bundle.main.bundleURL.standardizedFileURL == LaunchAgent.appURL else {
                return .skippedOutsideApplications
            }
            guard await canInstallNow() else { return .deferred(tag) }

            let directory = files.temporaryDirectory.appending(path: UUID().uuidString)
            try files.createDirectory(at: directory, withIntermediateDirectories: false)
            defer {
                do {
                    try files.removeItem(at: directory)
                } catch {
                    logger.error("Update cleanup failed. \(error.localizedDescription, privacy: .public)")
                }
            }
            let app = try await downloadAndVerify(release, in: directory)
            // A call can start during the download.
            guard await canInstallNow() else { return .deferred(tag) }
            _ = try files.replaceItemAt(LaunchAgent.appURL, withItemAt: app, options: .usingNewMetadataOnly)
            return .updating(tag)
        } catch {
            logger.error("Update failed. \(error.localizedDescription, privacy: .public)")
            return .failed((error as? UpdateError)?.message ?? "Could not install update")
        }
    }

    func relaunch(using launchAgent: LaunchAgent) async throws {
        if await launchAgent.isManagedByLaunchd() {
            exit(1)
        }
        try run("/usr/bin/open", ["-n", LaunchAgent.appURL.path])
    }

    private func fetch(_ url: URL, accepting contentType: String) async throws -> Data {
        var request = URLRequest(url: url)
        request.setValue(contentType, forHTTPHeaderField: "Accept")
        request.setValue("GranolaWatcher/\(Self.currentVersion)", forHTTPHeaderField: "User-Agent")
        let (data, response) = try await URLSession.shared.data(for: request)
        guard let http = response as? HTTPURLResponse else {
            throw UpdateError(message: "Invalid GitHub response")
        }
        guard http.statusCode == 200 else {
            throw UpdateError(message: "GitHub returned HTTP \(http.statusCode)")
        }
        return data
    }

    private func downloadAndVerify(_ release: Release, in directory: URL) async throws -> URL {
        let archiveURL = try release.url(for: archiveName)
        let checksumURL = try release.url(for: "SHA256SUMS")
        let checksumData = try await fetch(checksumURL, accepting: "application/octet-stream")
        guard let sums = String(data: checksumData, encoding: .utf8) else {
            throw UpdateError(message: "Invalid SHA256SUMS encoding")
        }
        let data = try await fetch(archiveURL, accepting: "application/octet-stream")
        try verifyChecksum(of: data, against: sums)
        let archive = directory.appending(path: archiveName)
        try data.write(to: archive)

        let extract = directory.appending(path: "extract")
        try run("/usr/bin/ditto", ["-xk", archive.path, extract.path])
        let app = extract.appending(path: "GranolaWatcher.app")
        guard files.isExecutableFile(atPath: app.appending(path: "Contents/MacOS/GranolaWatcher").path) else {
            throw UpdateError(message: "Missing app executable")
        }
        try run("/usr/bin/codesign", ["--verify", "--deep", "--strict", app.path])
        do {
            try run("/usr/bin/xattr", ["-dr", "com.apple.quarantine", app.path])
        } catch {
            let attributes = try run("/usr/bin/xattr", ["-r", app.path])
            if attributes.contains("com.apple.quarantine") { throw error }
        }
        return app
    }

    private func verifyChecksum(of data: Data, against sums: String) throws {
        let entries = sums.split(whereSeparator: \.isNewline).compactMap { line -> Substring? in
            let fields = line.split(whereSeparator: \.isWhitespace)
            guard fields.count == 2, fields[1] == archiveName || fields[1] == "*\(archiveName)" else { return nil }
            return fields[0]
        }
        guard entries.count == 1 else { throw UpdateError(message: "Missing or duplicate SHA-256 entry") }
        let digest = SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
        guard digest == entries[0].lowercased() else { throw UpdateError(message: "SHA-256 mismatch") }
    }

    @discardableResult
    private func run(_ executable: String, _ arguments: [String]) throws -> String {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: executable)
        process.arguments = arguments
        let output = Pipe()
        process.standardOutput = output
        try process.run()
        let data = output.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        guard process.terminationStatus == 0 else {
            let name = URL(fileURLWithPath: executable).lastPathComponent
            throw UpdateError(message: "\(name) failed (\(process.terminationStatus))")
        }
        return String(decoding: data, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)
    }
}
