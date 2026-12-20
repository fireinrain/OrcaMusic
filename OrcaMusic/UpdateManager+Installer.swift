//
//  UpdateManager+Installer.swift
//  OrcaMusic
//
//  Created by go love on 10/29/26.
//

import Foundation
import AppKit
import CryptoKit
import Security
import os

// MARK: - Update Manager Installer Extension

extension UpdateManager {
    nonisolated func processAndRelaunch(
        downloadedFile: URL,
        isZip: Bool,
        expectedSHA256: String? = nil
    ) async {
        let tempDir = FileManager.default.temporaryDirectory.appendingPathComponent("OrcaMusic_update_\(UUID().uuidString)")
        var launchedRelaunch = false
        defer {
            try? FileManager.default.removeItem(at: downloadedFile)
            if !launchedRelaunch {
                try? FileManager.default.removeItem(at: tempDir)
            }
        }

        do {
            if let expectedSHA256 {
                guard Self.verifyFileSHA256(at: downloadedFile, expectedHex: expectedSHA256) else {
                    await updateStatusError("安装包 SHA-256 校验失败，已中止安装".localized)
                    return
                }
            }

            let extractDir = tempDir.appendingPathComponent("extracted")
            try FileManager.default.createDirectory(at: extractDir, withIntermediateDirectories: true)

            let extractedAppURL = isZip
                ? try extractZip(downloadedFile: downloadedFile, extractDir: extractDir)
                : try extractDmg(downloadedFile: downloadedFile, tempDir: tempDir, extractDir: extractDir)

            guard let newApp = extractedAppURL, isValidAppBundle(at: newApp) else {
                await updateStatusError("安装包内未找到有效的 OrcaMusic.app".localized)
                return
            }

            guard verifyBundleIntegrity(at: newApp) else {
                await updateStatusError("新版本应用完整性或代码签名校验失败，已中止安装".localized)
                return
            }

            let targetAppURL = determineTargetAppURL()
            await MainActor.run {
                self.statusMessage = "更新完成，正在安全替换并重启应用...".localized
            }

            try launchRelaunchScript(newApp: newApp, targetAppURL: targetAppURL, tempDir: tempDir)
            launchedRelaunch = true
        } catch {
            await updateStatusError("安装更新失败: \(error.localizedDescription)")
        }
    }

    nonisolated static func verifyFileSHA256(at fileURL: URL, expectedHex: String) -> Bool {
        guard let handle = try? FileHandle(forReadingFrom: fileURL) else { return false }
        defer { try? handle.close() }

        var hasher = SHA256()
        while autoreleasepool(invoking: {
            let chunk = handle.readData(ofLength: 1024 * 1024)
            if chunk.isEmpty { return false }
            hasher.update(data: chunk)
            return true
        }) {}

        return FastHash.sha256Hex(of: hasher.finalize()) == expectedHex.lowercased()
    }

    // MARK: - Process Runner & Extraction

    private nonisolated static func runProcess(
        _ path: String,
        arguments: [String],
        captureStdErr: Bool = false
    ) throws -> (status: Int32, stderr: String) {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: path)
        process.arguments = arguments
        let errPipe = captureStdErr ? Pipe() : nil
        if let errPipe { process.standardError = errPipe }
        try process.run()
        process.waitUntilExit()
        let errText = errPipe.flatMap { String(data: $0.fileHandleForReading.readDataToEndOfFile(), encoding: .utf8) } ?? ""
        return (process.terminationStatus, errText)
    }

    private nonisolated func extractZip(downloadedFile: URL, extractDir: URL) throws -> URL? {
        let (status, _) = try Self.runProcess("/usr/bin/ditto", arguments: ["-x", "-k", downloadedFile.path, extractDir.path])
        guard status == 0 else {
            throw NSError(domain: "UpdateManager", code: -2, userInfo: [NSLocalizedDescriptionKey: "解压 ZIP 安装包失败"])
        }
        return findAppBundle(in: extractDir)
    }

    private nonisolated func extractDmg(downloadedFile: URL, tempDir: URL, extractDir: URL) throws -> URL? {
        let mountDir = tempDir.appendingPathComponent("mount")
        try FileManager.default.createDirectory(at: mountDir, withIntermediateDirectories: true)

        let (mountStatus, _) = try Self.runProcess(
            "/usr/bin/hdiutil",
            arguments: ["attach", downloadedFile.path, "-nobrowse", "-mountpoint", mountDir.path]
        )
        guard mountStatus == 0 else {
            throw NSError(domain: "UpdateManager", code: -3, userInfo: [NSLocalizedDescriptionKey: "挂载 DMG 安装镜像失败"])
        }
        defer {
            _ = try? Self.runProcess("/usr/bin/hdiutil", arguments: ["detach", mountDir.path, "-force"])
        }

        guard let appCandidate = findAppBundle(in: mountDir) else { return nil }
        let copiedApp = extractDir.appendingPathComponent("OrcaMusic.app")
        let (copyStatus, _) = try Self.runProcess("/usr/bin/ditto", arguments: [appCandidate.path, copiedApp.path])
        return copyStatus == 0 ? copiedApp : nil
    }

    // MARK: - Validation & Target Helpers

    private nonisolated func determineTargetAppURL() -> URL {
        let bundleURL = Bundle.main.bundleURL
        return bundleURL.path.contains("DerivedData")
            ? URL(fileURLWithPath: "/Applications/OrcaMusic.app")
            : bundleURL
    }

    private nonisolated func updateStatusError(_ message: String) async {
        await MainActor.run {
            self.isDownloading = false
            self.errorMessage = message
        }
    }

    nonisolated func findAppBundle(in directory: URL) -> URL? {
        let direct = directory.appendingPathComponent("OrcaMusic.app")
        if isValidAppBundle(at: direct) { return direct }

        if let contents = try? FileManager.default.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil),
           let top = contents.first(where: { $0.pathExtension == "app" && isValidAppBundle(at: $0) }) {
            return top
        }

        if let enumerator = FileManager.default.enumerator(
            at: directory,
            includingPropertiesForKeys: [.isDirectoryKey],
            options: [.skipsHiddenFiles]
        ) {
            for case let fileURL as URL in enumerator where fileURL.pathExtension == "app" && isValidAppBundle(at: fileURL) {
                return fileURL
            }
        }
        return nil
    }

    nonisolated func isValidAppBundle(at url: URL) -> Bool {
        FileManager.default.fileExists(atPath: url.appendingPathComponent("Contents/Info.plist").path) &&
        FileManager.default.fileExists(atPath: url.appendingPathComponent("Contents/MacOS").path)
    }

    nonisolated func verifyBundleIntegrity(at url: URL) -> Bool {
        guard isValidAppBundle(at: url),
              let plistData = try? Data(contentsOf: url.appendingPathComponent("Contents/Info.plist")),
              let plist = try? PropertyListSerialization.propertyList(from: plistData, format: nil) as? [String: Any],
              let bundleId = plist["CFBundleIdentifier"] as? String else {
            return false
        }

        guard bundleId == "com.golove.OrcaMusic" else {
            AppLogger.updater.error("升级包 Bundle ID 不匹配: \(bundleId, privacy: .private)")
            return false
        }

        guard let shortVersion = plist["CFBundleShortVersionString"] as? String, !shortVersion.isEmpty,
              let executableName = plist["CFBundleExecutable"] as? String else {
            return false
        }

        let execURL = url.appendingPathComponent("Contents/MacOS/\(executableName)")
        guard FileManager.default.isExecutableFile(atPath: execURL.path) else {
            AppLogger.updater.error("升级包主可执行文件缺失或无执行权限: \(execURL.path, privacy: .private)")
            return false
        }

        return verifyCodeSignature(at: url)
    }

    private nonisolated func verifyCodeSignature(at url: URL) -> Bool {
        guard let (status, errOutput) = try? Self.runProcess(
            "/usr/bin/codesign",
            arguments: ["--verify", "--deep", "--strict", url.path],
            captureStdErr: true
        ) else { return false }

        guard status == 0 else {
            AppLogger.updater.error("升级包代码签名校验失败: \(errOutput, privacy: .private)")
            return false
        }

        if let currentTeamId = Self.signingTeamIdentifier(for: Bundle.main.bundleURL) {
            guard let incomingTeamId = Self.signingTeamIdentifier(for: url),
                  incomingTeamId == currentTeamId else {
                return false
            }
        }
        return true
    }

    private nonisolated static func signingTeamIdentifier(for bundleURL: URL) -> String? {
        var staticCode: SecStaticCode?
        guard SecStaticCodeCreateWithPath(bundleURL as CFURL, [], &staticCode) == errSecSuccess,
              let code = staticCode else { return nil }
        var signingInfo: CFDictionary?
        guard SecCodeCopySigningInformation(code, SecCSFlags(rawValue: kSecCSSigningInformation), &signingInfo) == errSecSuccess,
              let info = signingInfo as? [String: Any] else { return nil }
        return info[kSecCodeInfoTeamIdentifier as String] as? String
    }

    private nonisolated func launchRelaunchScript(newApp: URL, targetAppURL: URL, tempDir: URL) throws {
        let scriptContent = """
        #!/bin/bash
        TARGET_PID=$1
        NEW_APP="$2"
        TARGET_APP="$3"
        TEMP_DIR="$4"
        BACKUP_APP="${TARGET_APP}.orcamusic_backup"

        for idx in {1..40}; do
            if ! kill -0 "$TARGET_PID" 2>/dev/null; then break; fi
            sleep 0.2
        done
        if kill -0 "$TARGET_PID" 2>/dev/null; then
            kill -9 "$TARGET_PID" 2>/dev/null || true
            sleep 0.3
        fi

        xattr -dr com.apple.quarantine "$NEW_APP" 2>/dev/null || true
        rm -rf "$BACKUP_APP" 2>/dev/null || true
        [ -d "$TARGET_APP" ] && mv "$TARGET_APP" "$BACKUP_APP" 2>/dev/null

        if /usr/bin/ditto "$NEW_APP" "$TARGET_APP" 2>/dev/null; then
            rm -rf "$BACKUP_APP" 2>/dev/null || true
            xattr -dr com.apple.quarantine "$TARGET_APP" 2>/dev/null || true
            open -n "$TARGET_APP" 2>/dev/null || open "$TARGET_APP"
        else
            if [ -d "$BACKUP_APP" ]; then
                rm -rf "$TARGET_APP" 2>/dev/null || true
                mv "$BACKUP_APP" "$TARGET_APP" 2>/dev/null
            fi
            open -n "$TARGET_APP" 2>/dev/null || open "$TARGET_APP"
        fi
        rm -rf "$TEMP_DIR" 2>/dev/null || true
        """

        let scriptURL = tempDir.appendingPathComponent("update_and_relaunch.sh")
        try scriptContent.write(to: scriptURL, atomically: true, encoding: .utf8)
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: scriptURL.path)

        let relaunchProcess = Process()
        relaunchProcess.executableURL = URL(fileURLWithPath: "/bin/bash")
        relaunchProcess.arguments = [
            scriptURL.path,
            "\(ProcessInfo.processInfo.processIdentifier)",
            newApp.path,
            targetAppURL.path,
            tempDir.path
        ]
        try relaunchProcess.run()

        Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(300))
            NSApp.terminate(nil)
        }
    }
}
