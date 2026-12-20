import XCTest
import AppKit
import AVFoundation
import CoreAudio
import CryptoKit
@testable import OrcaMusic

final class PerformanceBenchmarkTests: XCTestCase {

    private func measureMs(_ label: String, iterations: Int = 1, _ block: () throws -> Void) rethrows {
        let clock = ContinuousClock()
        let start = clock.now
        for _ in 0..<iterations {
            try block()
        }
        let elapsed = start.duration(to: clock.now)
        let ms = Double(elapsed.components.seconds) * 1000.0
            + Double(elapsed.components.attoseconds) / 1e15
        print("BENCH|\(label)|\(String(format: "%.3f", ms)) ms")
    }

    private func measureAsyncMs(_ label: String, iterations: Int = 1, _ block: () async throws -> Void) async rethrows {
        let clock = ContinuousClock()
        let start = clock.now
        for _ in 0..<iterations {
            try await block()
        }
        let elapsed = start.duration(to: clock.now)
        let ms = Double(elapsed.components.seconds) * 1000.0
            + Double(elapsed.components.attoseconds) / 1e15
        print("BENCH|\(label)|\(String(format: "%.3f", ms)) ms")
    }

    @MainActor
    func testBenchmarks() async throws {
        // 1. Lyrics YRC + Translation Parsing (80 lines x 12 words, 50 iterations)
        var yrcLines: [String] = ["[offset:100]"]
        var transLines: [String] = []
        for i in 0..<80 {
            let startMs = i * 3500 + 1000
            var row = "[\(startMs),3200]"
            for w in 0..<12 {
                row += "(\(startMs + w * 250),240,0)字\(w)"
            }
            yrcLines.append(row)
            let sec = Double(startMs) / 1000.0
            let m = Int(sec) / 60
            let s = Int(sec) % 60
            let cs = Int((sec - floor(sec)) * 100)
            transLines.append(String(format: "[%02d:%02d.%02d]Translation line number %d for benchmark", m, s, cs, i))
        }
        let sampleYRC = yrcLines.joined(separator: "\n")
        let sampleTrans = transLines.joined(separator: "\n")

        measureMs("lyrics_parse_yrc_50x") {
            for _ in 0..<50 {
                let parsed = LyricsService.shared.parseYRC(yrc: sampleYRC, translation: sampleTrans)
                XCTAssertEqual(parsed.count, 80)
            }
        }

        // 2. Lyrics LRC + Translation Parsing (200 lines, 50 iterations)
        var lrcLines: [String] = ["[offset:50]"]
        for i in 0..<200 {
            let sec = Double(i) * 2.15 + 1.0
            let m = Int(sec) / 60
            let s = Int(sec) % 60
            let ms = Int((sec - floor(sec)) * 1000)
            lrcLines.append(String(format: "[%02d:%02d.%03d]Sample lyric content line %d", m, s, ms, i))
        }
        let sampleLRC = lrcLines.joined(separator: "\n")

        measureMs("lyrics_parse_lrc_50x") {
            for _ in 0..<50 {
                let parsed = LyricsService.shared.parseLRC(lrc: sampleLRC, translation: sampleTrans)
                XCTAssertEqual(parsed.count, 200)
            }
        }

        // 3. Lyric Seek Lookup (findLyricIndex 50,000 random seeks in 200 lines)
        let parsedLRC = LyricsService.shared.parseLRC(lrc: sampleLRC, translation: nil)
        measureMs("lyrics_find_index_50k") {
            var acc = 0
            for i in 0..<50_000 {
                let t = Double((i * 73) % 430) + 0.37
                acc &+= LyricsService.shared.findLyricIndex(at: t, in: parsedLRC, currentIndex: 0)
            }
            XCTAssertGreaterThan(acc, 0)
        }

        // 4. LyricLine.progress(at:) on word-synced line (100,000 ticks)
        let parsedYRC = LyricsService.shared.parseYRC(yrc: sampleYRC, translation: nil)
        let sampleLine = parsedYRC[40]
        measureMs("lyrics_word_progress_100k") {
            var acc = 0.0
            for i in 0..<100_000 {
                let t = sampleLine.time + Double(i % 320) * 0.01
                acc += sampleLine.progress(at: t)
            }
            XCTAssertGreaterThan(acc, 0)
        }

        // 5. ArtworkColorExtractor (200 uncached extractions)
        let size = NSSize(width: 48, height: 48)
        let img = NSImage(size: size)
        img.lockFocus()
        NSColor(srgbRed: 0.85, green: 0.15, blue: 0.55, alpha: 1.0).setFill()
        NSRect(x: 0, y: 0, width: 24, height: 48).fill()
        NSColor(srgbRed: 0.15, green: 0.70, blue: 0.90, alpha: 1.0).setFill()
        NSRect(x: 24, y: 0, width: 24, height: 48).fill()
        img.unlockFocus()

        measureMs("artwork_color_extract_200x") {
            for i in 0..<200 {
                let p = ArtworkColorExtractor.shared.extractPalette(from: img, forSongId: 5_000_000 + i)
                XCTAssertEqual(p.colors.count, 4)
            }
        }

        // 6. AudioTapBuffer ingestPCM (10,000 stereo Float32 non-interleaved callbacks x 512 frames)
        let tapBuffer = AudioTapBuffer(fftSize: 1024)
        let tapID = UUID()
        let format = AudioStreamBasicDescription(
            mSampleRate: 48_000,
            mFormatID: kAudioFormatLinearPCM,
            mFormatFlags: kAudioFormatFlagIsFloat | kAudioFormatFlagIsNonInterleaved,
            mBytesPerPacket: 4,
            mFramesPerPacket: 1,
            mBytesPerFrame: 4,
            mChannelsPerFrame: 2,
            mBitsPerChannel: 32,
            mReserved: 0
        )
        tapBuffer.handlePrepare(format: format, tapID: tapID)
        tapBuffer.setActiveTapID(tapID)
        var left = (0..<512).map { sin(Float($0) * 0.1) * 0.6 }
        var right = (0..<512).map { cos(Float($0) * 0.1) * 0.6 }

        measureMs("audio_tap_ingest_10k") {
            left.withUnsafeMutableBytes { lBuf in
                right.withUnsafeMutableBytes { rBuf in
                    let abl = AudioBufferList.allocate(maximumBuffers: 2)
                    defer { free(abl.unsafeMutablePointer) }
                    abl[0] = AudioBuffer(mNumberChannels: 1, mDataByteSize: UInt32(lBuf.count), mData: lBuf.baseAddress)
                    abl[1] = AudioBuffer(mNumberChannels: 1, mDataByteSize: UInt32(rBuf.count), mData: rBuf.baseAddress)
                    for _ in 0..<10_000 {
                        tapBuffer.ingestPCM(bufferListPointer: abl.unsafeMutablePointer, numberFrames: 512, tapID: tapID)
                    }
                }
            }
        }

        // 7. APICache L2 disk write + read roundtrip (100 entries of 50 songs)
        let tempCacheDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("bench_apicache_\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: tempCacheDir) }
        let apiCache = APICache(diskCacheDirectory: tempCacheDir)
        let songs50 = (0..<50).map { idx in
            APISong(
                id: idx,
                name: "Benchmark Song \(idx)",
                artists: [APIArtistBrief(id: idx, name: "Artist \(idx)", picUrl: nil, img1v1Url: nil)],
                album: APIAlbumBrief(id: idx, name: "Album \(idx)", picUrl: "http://p1.music.126.net/test/\(idx).jpg"),
                duration: 210_000
            )
        }
        await measureAsyncMs("apicache_disk_roundtrip_100x") {
            for i in 0..<100 {
                await apiCache.set("playlist_bench_\(i)", value: songs50, ttl: 300)
            }
            await apiCache.waitForPendingDiskOperations()
            await apiCache.clearMemoryCacheOnly()
            for i in 0..<100 {
                let res: [APISong]? = await apiCache.get("playlist_bench_\(i)")
                XCTAssertEqual(res?.count, 50)
            }
        }

        // 8. DownloadManager localCoverURL hot lookup (5,000 calls for downloaded song)
        let dm = DownloadManager.shared
        let savedDownloads = dm.downloadedSongs
        let coverFile = dm.downloadsDirectory.appendingPathComponent("bench_cover_999999.jpg")
        try Data([0xFF, 0xD8, 0xFF, 0xD9]).write(to: coverFile)
        defer {
            try? FileManager.default.removeItem(at: coverFile)
            dm.replaceAllDownloadedSongs(savedDownloads)
        }
        dm.upsertDownloadedSong(DownloadedSong(
            id: 999_999,
            name: "Bench",
            artist: "Artist",
            album: "Album",
            coverUrl: nil,
            durationMs: 180_000,
            fileName: "bench_999999.mp3",
            localCoverName: "bench_cover_999999.jpg",
            localLyricName: nil,
            fileSize: 1024,
            downloadedAt: Date(),
            isLocalImport: false
        ))
        measureMs("download_local_cover_lookup_5k") {
            var hits = 0
            for _ in 0..<5_000 {
                if dm.localCoverURL(for: 999_999) != nil { hits += 1 }
            }
            XCTAssertEqual(hits, 5_000)
        }

        // 9. CustomPlaylistManager.addSong (150 songs added across playlists with 500 existing songs)
        let plFile = FileManager.default.temporaryDirectory
            .appendingPathComponent("bench_playlists_\(UUID().uuidString).json")
        defer { try? FileManager.default.removeItem(at: plFile) }
        let plMgr = CustomPlaylistManager(storageFileURL: plFile, loadOnInit: false)
        let p1 = plMgr.createPlaylist(name: "Existing")
        for i in 0..<500 {
            plMgr.addSong(APISong(id: 10_000 + i, name: "S\(i)", artists: nil, album: nil, duration: 180_000), toPlaylistId: p1.id)
        }
        let p2 = plMgr.createPlaylist(name: "Target")
        measureMs("custom_playlist_add_150_songs") {
            for i in 0..<150 {
                plMgr.addSong(APISong(id: 20_000 + i, name: "New\(i)", artists: nil, album: nil, duration: 180_000), toPlaylistId: p2.id)
            }
        }

        // 10. NetworkManager.isLoggedIn check (500 checks)
        measureMs("network_is_logged_in_500x") {
            var count = 0
            for _ in 0..<500 {
                if NetworkManager.shared.isLoggedIn { count += 1 }
            }
            _ = count
        }

        // 11. FluidAuraNSView palette update (20 song switches)
        let auraView = FluidAuraNSView(frame: NSRect(x: 0, y: 0, width: 1200, height: 800))
        auraView.layoutSubtreeIfNeeded()
        let paletteA = ArtworkColorExtractor.shared.extractPalette(from: img, forSongId: 8_000_001)
        let paletteB = ArtworkColorExtractor.shared.defaultPalette()
        measureMs("fluid_aura_update_20x") {
            for i in 0..<20 {
                auraView.update(
                    palette: i % 2 == 0 ? paletteA : paletteB,
                    songId: i,
                    isPlaying: true,
                    isFluidMotionEnabled: true
                )
            }
        }
    }
}
