import XCTest
import CryptoKit
@testable import OrcaMusic

final class UpdateVersionTests: XCTestCase {

    @MainActor
    func testSemanticVersionComparison() {
        // v1 > v2 -> true
        XCTAssertTrue(UpdateManager.isVersion("1.0.1", greaterThan: "1.0.0"))
        XCTAssertTrue(UpdateManager.isVersion("1.1.0", greaterThan: "1.0.9"))
        XCTAssertTrue(UpdateManager.isVersion("2.0.0", greaterThan: "1.9.9"))
        XCTAssertTrue(UpdateManager.isVersion("1.0.10", greaterThan: "1.0.2"))
        XCTAssertTrue(UpdateManager.isVersion("0.4.0", greaterThan: "0.3.9"))
        XCTAssertTrue(UpdateManager.isVersion("1.0.0.1", greaterThan: "1.0.0"))

        // v1 <= v2 -> false
        XCTAssertFalse(UpdateManager.isVersion("1.0.0", greaterThan: "1.0.0"))
        XCTAssertFalse(UpdateManager.isVersion("0.3.8", greaterThan: "0.3.9"))
        XCTAssertFalse(UpdateManager.isVersion("1.0.2", greaterThan: "1.0.10"))
        XCTAssertFalse(UpdateManager.isVersion("1.0.0", greaterThan: "1.0.0.1"))
    }

    @MainActor
    func testTrustedGitHubURLValidation() {
        XCTAssertTrue(UpdateManager.isTrustedGitHubURL(URL(string: "https://api.github.com/repos/golove/OrcaMusic/releases/assets/1")!))
        XCTAssertTrue(UpdateManager.isTrustedGitHubURL(URL(string: "https://github.com/golove/OrcaMusic/releases/download/v0.4.3/OrcaMusic.zip")!))
        XCTAssertTrue(UpdateManager.isTrustedGitHubURL(URL(string: "https://objects.githubusercontent.com/github-production-release-asset/123")!))
        XCTAssertTrue(UpdateManager.isTrustedGitHubURL(URL(string: "https://release-assets.githubusercontent.com/file.zip")!))

        XCTAssertFalse(UpdateManager.isTrustedGitHubURL(URL(string: "http://github.com/golove/OrcaMusic/releases/download/v0.4.3/OrcaMusic.zip")!))
        XCTAssertFalse(UpdateManager.isTrustedGitHubURL(URL(string: "https://evil-github.com/OrcaMusic.zip")!))
        XCTAssertFalse(UpdateManager.isTrustedGitHubURL(URL(string: "file:///tmp/OrcaMusic.zip")!))
    }

    @MainActor
    func testSHA256SumsParsingAndFileVerification() throws {
        let tempFile = FileManager.default.temporaryDirectory.appendingPathComponent("update_sha_test_\(UUID().uuidString).bin")
        defer { try? FileManager.default.removeItem(at: tempFile) }

        let payload = Data("OrcaMusic-update-payload".utf8)
        try payload.write(to: tempFile)
        let expectedHex = SHA256.hash(data: payload).map { String(format: "%02x", $0) }.joined()

        let sumsText = """
        \(expectedHex)  OrcaMusic.zip
        aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa *OrcaMusic.dmg
        not-a-valid-line
        """
        let parsed = UpdateManager.parseSHA256Sums(sumsText)
        XCTAssertEqual(parsed["OrcaMusic.zip"], expectedHex)
        XCTAssertEqual(parsed["OrcaMusic.dmg"], String(repeating: "a", count: 64))

        let assetWithDigest = GitHubAsset(
            id: 1,
            name: "OrcaMusic.zip",
            size: payload.count,
            url: nil,
            browserDownloadUrl: "https://github.com/golove/OrcaMusic/releases/download/v0.4.3/OrcaMusic.zip",
            digest: "sha256:\(expectedHex.uppercased())"
        )
        XCTAssertEqual(UpdateManager.extractSHA256Digest(from: assetWithDigest, checksums: [:]), expectedHex)

        let assetWithoutDigest = GitHubAsset(
            id: 2,
            name: "OrcaMusic.zip",
            size: payload.count,
            url: nil,
            browserDownloadUrl: "https://github.com/golove/OrcaMusic/releases/download/v0.4.3/OrcaMusic.zip",
            digest: nil
        )
        XCTAssertEqual(UpdateManager.extractSHA256Digest(from: assetWithoutDigest, checksums: parsed), expectedHex)

        XCTAssertTrue(UpdateManager.verifyFileSHA256(at: tempFile, expectedHex: expectedHex))
        XCTAssertFalse(UpdateManager.verifyFileSHA256(at: tempFile, expectedHex: String(repeating: "0", count: 64)))
    }

    @MainActor
    func testBundleIntegrityRejectsSubstringBundleIdAndUnsignedApp() throws {
        let tempDir = FileManager.default.temporaryDirectory.appendingPathComponent("bundle_test_\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let fakeApp = tempDir.appendingPathComponent("OrcaMusic.app")
        let macosDir = fakeApp.appendingPathComponent("Contents/MacOS")
        try FileManager.default.createDirectory(at: macosDir, withIntermediateDirectories: true)

        let execURL = macosDir.appendingPathComponent("OrcaMusic")
        try Data("#!/bin/sh\necho hi\n".utf8).write(to: execURL)
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: execURL.path)

        // Substring bundle ID should be rejected
        let spoofingPlist: [String: Any] = [
            "CFBundleIdentifier": "com.attacker.OrcaMusic.fake",
            "CFBundleExecutable": "OrcaMusic",
            "CFBundleShortVersionString": "0.4.3"
        ]
        let plistData1 = try PropertyListSerialization.data(fromPropertyList: spoofingPlist, format: .xml, options: 0)
        try plistData1.write(to: fakeApp.appendingPathComponent("Contents/Info.plist"))
        XCTAssertFalse(UpdateManager.shared.verifyBundleIntegrity(at: fakeApp))

        // Exact bundle ID but unsigned executable should also be rejected
        let unsignedPlist: [String: Any] = [
            "CFBundleIdentifier": "com.golove.OrcaMusic",
            "CFBundleExecutable": "OrcaMusic",
            "CFBundleShortVersionString": "0.4.3"
        ]
        let plistData2 = try PropertyListSerialization.data(fromPropertyList: unsignedPlist, format: .xml, options: 0)
        try plistData2.write(to: fakeApp.appendingPathComponent("Contents/Info.plist"))
        XCTAssertFalse(UpdateManager.shared.verifyBundleIntegrity(at: fakeApp))
    }
}
