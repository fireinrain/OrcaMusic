import XCTest
@testable import OrcaMusic

final class PlayerStateTests: XCTestCase {

    private func makeSong(id: Int, name: String) -> APISong {
        APISong(
            id: id,
            name: name,
            artists: [APIArtistBrief(id: 1, name: "Tester", picUrl: nil, img1v1Url: nil)],
            album: nil,
            duration: 180_000
        )
    }

    @MainActor
    func testShuffledNextIndexStaysStableBetweenPreloadTicks() {
        let player = PlayerManager()
        let songs = (1...5).map { makeSong(id: $0, name: "Song \($0)") }
        player.playlist = songs
        player.currentIndex = 0
        player.currentSong = songs[0]
        player.isShuffled = true

        let firstIdx = player.resolveNextIndex()
        XCTAssertNotNil(firstIdx)
        XCTAssertNotEqual(firstIdx, 0)

        for _ in 0..<10 {
            XCTAssertEqual(player.resolveNextIndex(), firstIdx)
            XCTAssertEqual(player.getNextSong()?.id, songs[firstIdx!].id)
        }

        player.invalidatePreload()
        XCTAssertNil(player.nextShuffledIndex)
    }

    @MainActor
    func testPlayNextAdjustsCurrentIndexWhenMovingEarlierSong() {
        let player = PlayerManager()
        let songs = (1...4).map { makeSong(id: $0, name: "Song \($0)") }
        player.playlist = songs
        player.currentIndex = 2
        player.currentSong = songs[2]

        // Moving song[0] (before currentIndex=2) to play next should decrement currentIndex to 1
        // and place song[0] right after it at index 2.
        player.playNext(songs[0])

        XCTAssertEqual(player.currentIndex, 1)
        XCTAssertEqual(player.playlist[player.currentIndex].id, 3)
        XCTAssertEqual(player.playlist[player.currentIndex + 1].id, 1)
    }

    @MainActor
    func testClearPlaylistResetsAllPlaybackMetadata() {
        let player = PlayerManager()
        let song = makeSong(id: 42, name: "Track")
        player.playlist = [song]
        player.currentIndex = 0
        player.currentSong = song
        player.currentAudioSpec = AudioQualitySpec()
        player.lyrics = [LyricLine(time: 0, text: "Line 1")]
        player.currentTime = 45
        player.currentSecond = 45
        player.sliderProgress = 0.5
        player.duration = 90

        player.clearPlaylist()

        XCTAssertTrue(player.playlist.isEmpty)
        XCTAssertEqual(player.currentIndex, -1)
        XCTAssertNil(player.currentSong)
        XCTAssertNil(player.currentAudioSpec)
        XCTAssertTrue(player.lyrics.isEmpty)
        XCTAssertEqual(player.currentTime, 0)
        XCTAssertEqual(player.currentSecond, 0)
        XCTAssertEqual(player.sliderProgress, 0)
        XCTAssertEqual(player.duration, 0)
    }

    @MainActor
    func testResetClientSessionClearsInMemoryCookies() {
        let client = NetworkManager.makeClient()
        client.setCookie("MUSIC_U=secret_token; __csrf=abc")
        XCTAssertEqual(client.currentCookies["MUSIC_U"], "secret_token")

        // Confirm recreating client via makeClient starts with clean cookie store
        let freshClient = NetworkManager.makeClient()
        XCTAssertNil(freshClient.currentCookies["MUSIC_U"])
        XCTAssertFalse(freshClient.autoUnblock)
    }
}
