import Foundation
import AppKit
import Observation

public struct GitHubReleaseAsset: Codable, Sendable, Equatable {
    public let name: String
    public let browser_download_url: String
    public let size: Int
}

public struct GitHubRelease: Codable, Identifiable, Sendable, Equatable {
    public var id: String { tag_name }
    public let tag_name: String
    public let name: String?
    public let body: String?
    public let published_at: String?
    public let html_url: String
    public let assets: [GitHubReleaseAsset]

    public var updateAsset: GitHubReleaseAsset? {
        assets.first { $0.name.hasSuffix(".dmg") } ?? assets.first { $0.name.hasSuffix(".zip") }
    }

    public var zipAsset: GitHubReleaseAsset? {
        assets.first { $0.name.hasSuffix(".zip") }
    }

    public var dmgAsset: GitHubReleaseAsset? {
        assets.first { $0.name.hasSuffix(".dmg") }
    }
}

public enum UpdateState: Equatable, Sendable {
    case idle
    case checking
    case upToDate
    case available(GitHubRelease)
    case downloading(progress: Double)
    case extracting
    case readyToRelaunch
    case error(String)
}

@Observable
@MainActor
public final class UpdateManager: NSObject {
    public static let shared = UpdateManager()

    public var state: UpdateState = .idle
    public var showUpdateSheet: Bool = false
    public var currentVersion: String {
        Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "1.0.0"
    }

    private let githubRepo = "Ghostkwebb/Chibiori"

    private override init() {
        super.init()
    }

    /// Compares two semver strings like "v1.0.1" and "1.0.0"
    public static func isVersion(_ remote: String, newerThan local: String) -> Bool {
        let cleanRemote = remote.trimmingCharacters(in: CharacterSet(charactersIn: "vV")).trimmingCharacters(in: .whitespacesAndNewlines)
        let cleanLocal = local.trimmingCharacters(in: CharacterSet(charactersIn: "vV")).trimmingCharacters(in: .whitespacesAndNewlines)

        let remoteParts = cleanRemote.split(separator: ".").compactMap { Int($0) }
        let localParts = cleanLocal.split(separator: ".").compactMap { Int($0) }

        let count = max(remoteParts.count, localParts.count)
        for i in 0..<count {
            let r = i < remoteParts.count ? remoteParts[i] : 0
            let l = i < localParts.count ? localParts[i] : 0
            if r > l { return true }
            if r < l { return false }
        }
        return false
    }

    /// Queries GitHub API for the latest release
    public func checkForUpdates(manual: Bool = false) {
        guard state != .checking && !isDownloading else { return }
        state = .checking

        Task {
            do {
                guard let url = URL(string: "https://api.github.com/repos/\(githubRepo)/releases/latest") else {
                    throw NSError(domain: "Update", code: 1, userInfo: [NSLocalizedDescriptionKey: "Invalid GitHub URL"])
                }

                var request = URLRequest(url: url)
                request.setValue("application/vnd.github.v3+json", forHTTPHeaderField: "Accept")
                request.setValue("Chibiori-macOS-Updater/1.0", forHTTPHeaderField: "User-Agent")

                let (data, response) = try await URLSession.shared.data(for: request)
                guard let httpResponse = response as? HTTPURLResponse else {
                    throw NSError(domain: "Update", code: 2, userInfo: [NSLocalizedDescriptionKey: "Invalid server response"])
                }

                if httpResponse.statusCode == 404 {
                    // No releases published yet
                    self.state = .upToDate
                    if manual { self.showUpdateSheet = true }
                    return
                }

                guard httpResponse.statusCode == 200 else {
                    throw NSError(domain: "Update", code: httpResponse.statusCode, userInfo: [NSLocalizedDescriptionKey: "GitHub API returned status \(httpResponse.statusCode)"])
                }

                let release = try JSONDecoder().decode(GitHubRelease.self, from: data)

                if Self.isVersion(release.tag_name, newerThan: self.currentVersion) {
                    self.state = .available(release)
                    self.showUpdateSheet = true
                } else {
                    self.state = .upToDate
                    if manual { self.showUpdateSheet = true }
                }
            } catch {
                self.state = .error(error.localizedDescription)
                if manual { self.showUpdateSheet = true }
            }
        }
    }

    private var isDownloading: Bool {
        if case .downloading = state { return true }
        return false
    }

    /// Downloads, unpacks (.zip or .dmg), replaces the app bundle, and relaunches
    public func downloadAndInstallUpdate(release: GitHubRelease) {
        guard let asset = release.updateAsset,
              let downloadURL = URL(string: asset.browser_download_url) else {
            // Fallback: open release page in browser if no update asset is attached
            if let webURL = URL(string: release.html_url) {
                NSWorkspace.shared.open(webURL)
            }
            return
        }

        let isDmg = asset.name.hasSuffix(".dmg")
        self.state = .downloading(progress: 0.0)

        Task.detached(priority: .userInitiated) {
            do {
                let tempDir = FileManager.default.temporaryDirectory.appendingPathComponent("Chibiori_Update_\(UUID().uuidString)")
                try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
                let downloadDest = tempDir.appendingPathComponent(asset.name)

                // Download archive or disk image
                var request = URLRequest(url: downloadURL)
                request.setValue("Chibiori-macOS-Updater/1.0", forHTTPHeaderField: "User-Agent")

                let (tempDownloadedURL, response) = try await URLSession.shared.download(for: request)
                guard let httpResponse = response as? HTTPURLResponse, httpResponse.statusCode == 200 else {
                    throw NSError(domain: "Update", code: 3, userInfo: [NSLocalizedDescriptionKey: "Failed to download update bundle"])
                }

                try FileManager.default.moveItem(at: tempDownloadedURL, to: downloadDest)

                await MainActor.run {
                    self.state = .extracting
                }

                let newAppURL = tempDir.appendingPathComponent("Chibiori.app")

                if isDmg {
                    // Mount DMG without browsing/GUI
                    let mountPoint = tempDir.appendingPathComponent("MountPoint")
                    try FileManager.default.createDirectory(at: mountPoint, withIntermediateDirectories: true)

                    let mountProcess = Process()
                    mountProcess.executableURL = URL(fileURLWithPath: "/usr/bin/hdiutil")
                    mountProcess.arguments = ["attach", downloadDest.path, "-nobrowse", "-readonly", "-mountpoint", mountPoint.path]
                    try mountProcess.run()
                    mountProcess.waitUntilExit()

                    defer {
                        // Ensure DMG is unmounted
                        let detachProcess = Process()
                        detachProcess.executableURL = URL(fileURLWithPath: "/usr/bin/hdiutil")
                        detachProcess.arguments = ["detach", mountPoint.path, "-force"]
                        try? detachProcess.run()
                        detachProcess.waitUntilExit()
                    }

                    guard mountProcess.terminationStatus == 0 else {
                        throw NSError(domain: "Update", code: 4, userInfo: [NSLocalizedDescriptionKey: "Failed to mount update disk image"])
                    }

                    // Locate Chibiori.app on mounted volume
                    let mountedAppURL = mountPoint.appendingPathComponent("Chibiori.app")
                    guard FileManager.default.fileExists(atPath: mountedAppURL.path) else {
                        throw NSError(domain: "Update", code: 5, userInfo: [NSLocalizedDescriptionKey: "Disk image does not contain Chibiori.app"])
                    }

                    // Copy Chibiori.app out of the DMG using ditto
                    let copyProcess = Process()
                    copyProcess.executableURL = URL(fileURLWithPath: "/usr/bin/ditto")
                    copyProcess.arguments = [mountedAppURL.path, newAppURL.path]
                    try copyProcess.run()
                    copyProcess.waitUntilExit()

                    guard copyProcess.terminationStatus == 0 else {
                        throw NSError(domain: "Update", code: 6, userInfo: [NSLocalizedDescriptionKey: "Failed to copy application from disk image"])
                    }
                } else {
                    // Unzip using /usr/bin/ditto (preserves macOS app metadata and symlinks)
                    let extractProcess = Process()
                    extractProcess.executableURL = URL(fileURLWithPath: "/usr/bin/ditto")
                    extractProcess.arguments = ["-xk", downloadDest.path, tempDir.path]
                    try extractProcess.run()
                    extractProcess.waitUntilExit()

                    guard extractProcess.terminationStatus == 0 else {
                        throw NSError(domain: "Update", code: 4, userInfo: [NSLocalizedDescriptionKey: "Failed to extract update package"])
                    }
                }

                guard FileManager.default.fileExists(atPath: newAppURL.path) else {
                    throw NSError(domain: "Update", code: 7, userInfo: [NSLocalizedDescriptionKey: "Update payload does not contain Chibiori.app"])
                }

                // Strip quarantine attribute
                let xattrProcess = Process()
                xattrProcess.executableURL = URL(fileURLWithPath: "/usr/bin/xattr")
                xattrProcess.arguments = ["-dr", "com.apple.quarantine", newAppURL.path]
                try? xattrProcess.run()
                xattrProcess.waitUntilExit()

                // Target current running bundle path (or /Applications/Chibiori.app fallback)
                let targetAppURL: URL = Bundle.main.bundleURL.pathExtension == "app" ?
                    Bundle.main.bundleURL :
                    URL(fileURLWithPath: "/Applications/Chibiori.app")

                await MainActor.run {
                    self.state = .readyToRelaunch
                    self.executeRelaunchHelper(newAppURL: newAppURL, targetAppURL: targetAppURL, tempDir: tempDir)
                }
            } catch {
                await MainActor.run {
                    self.state = .error(error.localizedDescription)
                }
            }
        }
    }

    private static func shellSingleQuoted(_ path: String) -> String {
        "'" + path.replacingOccurrences(of: "'", with: "'\\''") + "'"
    }

    public static func buildRelaunchScript(
        currentPID: Int32,
        newAppPath: String,
        targetAppPath: String,
        tempDirPath: String
    ) -> String {
        let quotedTarget = shellSingleQuoted(targetAppPath)
        let quotedNewApp = shellSingleQuoted(newAppPath)
        let quotedTempDir = shellSingleQuoted(tempDirPath)

        return """
        #!/bin/bash
        for i in {1..50}; do
            if ! kill -0 \(currentPID) 2>/dev/null; then
                break
            fi
            sleep 0.1
        done

        if kill -0 \(currentPID) 2>/dev/null; then
            kill -TERM \(currentPID) 2>/dev/null || true
            for i in {1..30}; do
                if ! kill -0 \(currentPID) 2>/dev/null; then
                    break
                fi
                sleep 0.1
            done
        fi

        if kill -0 \(currentPID) 2>/dev/null; then
            kill -KILL \(currentPID) 2>/dev/null || true
            for i in {1..20}; do
                if ! kill -0 \(currentPID) 2>/dev/null; then
                    break
                fi
                sleep 0.1
            done
        fi

        sleep 0.2

        rm -rf \(quotedTarget)
        mv \(quotedNewApp) \(quotedTarget)
        rm -rf \(quotedTempDir)

        xattr -dr com.apple.quarantine \(quotedTarget) 2>/dev/null || true
        open \(quotedTarget)
        """
    }

    /// Spawns a detached background shell helper to replace the running bundle and launch the new version.
    private func executeRelaunchHelper(newAppURL: URL, targetAppURL: URL, tempDir: URL) {
        let currentPID = ProcessInfo.processInfo.processIdentifier
        let scriptContent = Self.buildRelaunchScript(
            currentPID: currentPID,
            newAppPath: newAppURL.path,
            targetAppPath: targetAppURL.path,
            tempDirPath: tempDir.path
        )

        let helperScriptURL = FileManager.default.temporaryDirectory.appendingPathComponent("chibiori_relaunch.sh")
        try? scriptContent.write(to: helperScriptURL, atomically: true, encoding: .utf8)
        let chmodProcess = Process()
        chmodProcess.executableURL = URL(fileURLWithPath: "/bin/chmod")
        chmodProcess.arguments = ["+x", helperScriptURL.path]
        try? chmodProcess.run()
        chmodProcess.waitUntilExit()

        let launchProcess = Process()
        launchProcess.executableURL = URL(fileURLWithPath: "/usr/bin/nohup")
        launchProcess.arguments = ["/bin/bash", helperScriptURL.path]
        launchProcess.currentDirectoryURL = FileManager.default.temporaryDirectory
        launchProcess.standardInput = FileHandle.nullDevice
        launchProcess.standardOutput = FileHandle.nullDevice
        launchProcess.standardError = FileHandle.nullDevice
        try? launchProcess.run()

        // Dismiss the update sheet and any attached sheets so AppKit doesn't block termination.
        self.showUpdateSheet = false
        for window in NSApp.windows {
            if let sheet = window.attachedSheet {
                window.endSheet(sheet)
            }
        }

        // Gracefully terminate AppKit so pending delegates/stores can flush before the helper swaps the bundle.
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) {
            NSApp.terminate(nil)
        }

        // Guaranteed fallback if AppKit still refuses to terminate.
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) {
            exit(0)
        }
    }
}
