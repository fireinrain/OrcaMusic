import XCTest
@testable import OrcaMusic

final class SleepTimerTests: XCTestCase {

    @MainActor
    override func setUp() async throws {
        SleepTimerManager.shared.cancel()
    }

    @MainActor
    override func tearDown() async throws {
        SleepTimerManager.shared.cancel()
    }

    @MainActor
    func testInitialState() async {
        let mgr = SleepTimerManager.shared
        XCTAssertFalse(mgr.isActive)
        XCTAssertEqual(mgr.activeOption, .off)
        XCTAssertEqual(mgr.remainingSeconds, 0)
        XCTAssertEqual(mgr.remainingFormatted, "")
        XCTAssertEqual(mgr.shortBadgeText, "")
    }

    @MainActor
    func testMinutesTimerStartAndCancel() async {
        let mgr = SleepTimerManager.shared
        let player = PlayerManager()

        mgr.start(option: .minutes(15), player: player)

        XCTAssertTrue(mgr.isActive)
        XCTAssertEqual(mgr.activeOption, .minutes(15))
        XCTAssertEqual(mgr.remainingSeconds, 900)
        XCTAssertEqual(mgr.shortBadgeText, "15m")
        XCTAssertEqual(mgr.remainingFormatted, "15:00")

        mgr.cancel()

        XCTAssertFalse(mgr.isActive)
        XCTAssertEqual(mgr.activeOption, .off)
        XCTAssertEqual(mgr.remainingSeconds, 0)
    }

    @MainActor
    func testEndOfSongOptionAndCompletion() async {
        let mgr = SleepTimerManager.shared
        let player = PlayerManager()

        mgr.start(option: .endOfSong, player: player)

        XCTAssertTrue(mgr.isActive)
        XCTAssertEqual(mgr.activeOption, .endOfSong)
        XCTAssertEqual(mgr.remainingFormatted, "播完即停".localized)
        XCTAssertEqual(mgr.shortBadgeText, "1曲".localized)

        mgr.handleSongEnded()

        XCTAssertFalse(mgr.isActive)
        XCTAssertEqual(mgr.activeOption, .off)
    }

    @MainActor
    func testCancelPreventsLateTickFromPausingPlayer() async {
        let mgr = SleepTimerManager()
        let player = PlayerManager()
        player.isPlaying = true

        mgr.start(option: .minutes(10), player: player)
        mgr.cancel()

        // 模拟取消后 RunLoop 若有残余 tick 到达，不能错误暂停播放器
        mgr.simulateTickForTesting()

        XCTAssertFalse(mgr.isActive)
        XCTAssertEqual(mgr.activeOption, .off)
        XCTAssertTrue(player.isPlaying)
    }

    @MainActor
    func testFadeOutUsesTransientGainWithoutOverwritingUserDefaultsVolume() async throws {
        let suiteName = "SleepTimerTests.\(UUID().uuidString)"
        let isolatedDefaults = UserDefaults(suiteName: suiteName)!
        defer { isolatedDefaults.removePersistentDomain(forName: suiteName) }

        let volumeKey = "player_volume"
        let mgr = SleepTimerManager()
        let player = PlayerManager(userDefaults: isolatedDefaults)
        player.volume = 0.72
        player.sleepFadeGain = 1.0

        mgr.start(option: .minutes(1), player: player)
        mgr.startFadeOutForTesting(duration: 0.25, stepInterval: 0.05)

        let deadline = Date().addingTimeInterval(3.0)
        while player.sleepFadeGain >= 1.0 && Date() < deadline {
            try await Task.sleep(for: .milliseconds(40))
        }

        XCTAssertLessThan(player.sleepFadeGain, 1.0)
        XCTAssertEqual(player.volume, 0.72, accuracy: 0.0001)
        XCTAssertEqual(isolatedDefaults.double(forKey: volumeKey), 0.72, accuracy: 0.0001)

        mgr.cancel()
        XCTAssertEqual(player.sleepFadeGain, 1.0, accuracy: 0.0001)
    }
}
