import XCTest
import AppKit
import SwiftUI
import ImageIO
@testable import OrcaMusic

final class Phase3ArchitectureAndIsolationTests: XCTestCase {

    private func makeSong(id: Int, name: String) -> APISong {
        APISong(
            id: id,
            name: name,
            artists: [APIArtistBrief(id: 1, name: "Artist", picUrl: nil, img1v1Url: nil)],
            album: nil,
            duration: 180_000
        )
    }

    // MARK: - AppLogger

    func testAppLoggerCategoriesEmitWithoutCrashing() {
        let sensitiveURL = "https://example.com/private/token=secret"
        AppLogger.playback.debug("Phase3 test playback log: \(sensitiveURL, privacy: .private)")
        AppLogger.network.debug("Phase3 test network log")
        AppLogger.cache.debug("Phase3 test cache log")
        AppLogger.download.debug("Phase3 test download log")
        AppLogger.updater.debug("Phase3 test updater log")
        AppLogger.storage.debug("Phase3 test storage log")
        AppLogger.audio.debug("Phase3 test audio log")
        AppLogger.ui.debug("Phase3 test ui log")
    }

    // MARK: - Public AppKit Overlay Scroller Configurator

    @MainActor
    func testThinScrollerConfiguratorAppliesPublicOverlayStyleWithoutSwizzling() {
        let rootView = NSView(frame: NSRect(x: 0, y: 0, width: 300, height: 300))
        let scrollView = NSScrollView(frame: NSRect(x: 0, y: 0, width: 200, height: 200))
        scrollView.scrollerStyle = .legacy
        rootView.addSubview(scrollView)

        ThinScrollerConfigurator.shared.applyOverlayStyle(in: rootView)
        XCTAssertEqual(scrollView.scrollerStyle, .overlay)
    }

    @MainActor
    func testThinScrollerConfiguratorInstallsSubtleScrollerOnlyOnEnabledScrollbars() {
        XCTAssertTrue(SubtleOverlayScroller.isCompatibleWithOverlayScrollers)

        let rootView = NSView(frame: NSRect(x: 0, y: 0, width: 300, height: 300))

        let visibleScrollView = NSScrollView(frame: NSRect(x: 0, y: 0, width: 200, height: 200))
        visibleScrollView.hasVerticalScroller = true
        visibleScrollView.hasHorizontalScroller = false
        visibleScrollView.scrollerStyle = .legacy
        rootView.addSubview(visibleScrollView)

        let hiddenIndicatorsScrollView = NSScrollView(frame: NSRect(x: 0, y: 0, width: 200, height: 200))
        hiddenIndicatorsScrollView.hasVerticalScroller = false
        hiddenIndicatorsScrollView.hasHorizontalScroller = false
        rootView.addSubview(hiddenIndicatorsScrollView)

        ThinScrollerConfigurator.shared.applyOverlayStyle(in: rootView)

        XCTAssertEqual(visibleScrollView.scrollerStyle, .overlay)
        XCTAssertTrue(visibleScrollView.verticalScroller is SubtleOverlayScroller)
        XCTAssertFalse(visibleScrollView.horizontalScroller is SubtleOverlayScroller)

        XCTAssertFalse(hiddenIndicatorsScrollView.verticalScroller is SubtleOverlayScroller)
        XCTAssertFalse(hiddenIndicatorsScrollView.horizontalScroller is SubtleOverlayScroller)
    }

    @MainActor
    func testSubtleOverlayScrollerColorBlendsWithThemeAndRespectsAppearances() throws {
        let darkAppearance = try XCTUnwrap(NSAppearance(named: .darkAqua))
        let lightAppearance = try XCTUnwrap(NSAppearance(named: .aqua))
        let sakura = NSColor(AppTheme.sakura.primaryColor)
        let ocean = NSColor(AppTheme.ocean.primaryColor)

        let darkResting = SubtleOverlayScroller.resolvedKnobColor(
            appearance: darkAppearance,
            accentColor: sakura,
            isHoveredOrActive: false
        )
        let darkHovered = SubtleOverlayScroller.resolvedKnobColor(
            appearance: darkAppearance,
            accentColor: sakura,
            isHoveredOrActive: true
        )
        let lightResting = SubtleOverlayScroller.resolvedKnobColor(
            appearance: lightAppearance,
            accentColor: sakura,
            isHoveredOrActive: false
        )
        let lightHovered = SubtleOverlayScroller.resolvedKnobColor(
            appearance: lightAppearance,
            accentColor: sakura,
            isHoveredOrActive: true
        )
        let darkOcean = SubtleOverlayScroller.resolvedKnobColor(
            appearance: darkAppearance,
            accentColor: ocean,
            isHoveredOrActive: false
        )

        XCTAssertLessThanOrEqual(darkResting.alphaComponent, 0.20)
        XCTAssertLessThan(darkResting.alphaComponent, darkHovered.alphaComponent)
        XCTAssertLessThanOrEqual(lightResting.alphaComponent, 0.20)
        XCTAssertLessThan(lightResting.alphaComponent, lightHovered.alphaComponent)

        let sakuraSRGB = try XCTUnwrap(darkResting.usingColorSpace(.sRGB))
        let oceanSRGB = try XCTUnwrap(darkOcean.usingColorSpace(.sRGB))
        let channelDelta = abs(sakuraSRGB.redComponent - oceanSRGB.redComponent)
            + abs(sakuraSRGB.blueComponent - oceanSRGB.blueComponent)
        XCTAssertGreaterThan(channelDelta, 0.08)
    }

    @MainActor
    func testThinScrollerConfiguratorUpdatesAccentColorInPlace() throws {
        let scrollView = NSScrollView(frame: NSRect(x: 0, y: 0, width: 220, height: 220))
        scrollView.hasVerticalScroller = true
        ThinScrollerConfigurator.shared.applyOverlayStyle(in: scrollView)

        let initialScroller = try XCTUnwrap(scrollView.verticalScroller as? SubtleOverlayScroller)
        let oceanNSColor = NSColor(AppTheme.ocean.primaryColor)
        ThinScrollerConfigurator.shared.updateAccentColor(oceanNSColor, in: scrollView)

        XCTAssertTrue(scrollView.verticalScroller === initialScroller)

        let expected = try XCTUnwrap(oceanNSColor.usingColorSpace(.sRGB))
        let actual = try XCTUnwrap(initialScroller.accentColor.usingColorSpace(.sRGB))
        XCTAssertEqual(actual.redComponent, expected.redComponent, accuracy: 0.01)
        XCTAssertEqual(actual.greenComponent, expected.greenComponent, accuracy: 0.01)
        XCTAssertEqual(actual.blueComponent, expected.blueComponent, accuracy: 0.01)
    }

    @MainActor
    func testSubtleOverlayScrollerRendersKnobPixelsAfterFlashScrollers() throws {
        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 240, height: 240),
            styleMask: [.titled],
            backing: .buffered,
            defer: false
        )
        let scrollView = NSScrollView(frame: NSRect(x: 0, y: 0, width: 240, height: 240))
        scrollView.documentView = NSView(frame: NSRect(x: 0, y: 0, width: 240, height: 1600))
        scrollView.hasVerticalScroller = true

        ThinScrollerConfigurator.shared.applyOverlayStyle(in: scrollView)
        let scroller = try XCTUnwrap(scrollView.verticalScroller as? SubtleOverlayScroller)

        window.contentView = scrollView
        scrollView.layoutSubtreeIfNeeded()
        scrollView.tile()
        scrollView.flashScrollers()
        RunLoop.main.run(until: Date().addingTimeInterval(0.05))

        XCTAssertFalse(scroller.rect(for: .knob).isEmpty)

        // CI runners have no on-screen window, so flash/appearance state can make
        // cacheDisplay empty. Render the knob directly into a bitmap context to
        // deterministically verify the custom scroller draws visible pixels.
        let width = Int(ceil(scroller.bounds.width))
        let height = Int(ceil(scroller.bounds.height))
        XCTAssertGreaterThan(width, 0)
        XCTAssertGreaterThan(height, 0)

        let rep = try XCTUnwrap(NSBitmapImageRep(
            bitmapDataPlanes: nil,
            pixelsWide: width,
            pixelsHigh: height,
            bitsPerSample: 8,
            samplesPerPixel: 4,
            hasAlpha: true,
            isPlanar: false,
            colorSpaceName: .deviceRGB,
            bytesPerRow: 0,
            bitsPerPixel: 0
        ))
        let context = try XCTUnwrap(NSGraphicsContext(bitmapImageRep: rep))
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = context
        context.cgContext.clear(CGRect(x: 0, y: 0, width: width, height: height))
        scroller.drawKnob()
        context.flushGraphics()
        NSGraphicsContext.restoreGraphicsState()

        var renderedPixels = 0
        for y in 0..<rep.pixelsHigh {
            for x in 0..<rep.pixelsWide {
                if let color = rep.colorAt(x: x, y: y), color.alphaComponent > 0.001 {
                    renderedPixels += 1
                }
            }
        }
        XCTAssertGreaterThan(renderedPixels, 0)
    }

    // MARK: - 30Hz / 4Hz Visibility Gating

    @MainActor
    func testPlayerTimeObserverDowngradesWhenWindowOrFMHidden() {
        let suiteName = "VisibilityGatingTests.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suiteName)!
        defer { defaults.removePersistentDomain(forName: suiteName) }

        let player = PlayerManager(userDefaults: defaults)
        player.isMainWindowVisible = true
        player.isShowingLyrics = false
        player.isPersonalFMViewVisible = false
        player.isPersonalFM = true // 后台播放 FM 但不在 FM 界面 -> 应保持 4Hz

        XCTAssertEqual(player.currentTimeObserverTimescale, 4)

        player.isPersonalFMViewVisible = true
        XCTAssertEqual(player.currentTimeObserverTimescale, 15)

        // 主窗口被最小化/遮挡时即使还在歌词页/FM页也应立即降为 4Hz
        player.isShowingLyrics = true
        player.isMainWindowVisible = false
        XCTAssertEqual(player.currentTimeObserverTimescale, 4)
    }

    // MARK: - Queue Reordering & UserDefaults Isolation

    @MainActor
    func testQueueMoveAndRemoveAdjustsCurrentIndexAndPreservesStandardDefaults() {
        let suiteName = "QueueTests.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suiteName)!
        defer { defaults.removePersistentDomain(forName: suiteName) }

        let sentinel = 0.4321
        let hadSaved = UserDefaults.standard.object(forKey: "player_volume")
        UserDefaults.standard.set(sentinel, forKey: "player_volume")
        defer {
            if let hadSaved {
                UserDefaults.standard.set(hadSaved, forKey: "player_volume")
            } else {
                UserDefaults.standard.removeObject(forKey: "player_volume")
            }
        }

        let player = PlayerManager(userDefaults: defaults)
        player.volume = 0.91
        XCTAssertEqual(UserDefaults.standard.double(forKey: "player_volume"), sentinel, accuracy: 0.0001)
        XCTAssertEqual(defaults.double(forKey: "player_volume"), 0.91, accuracy: 0.0001)

        let songs = (1...4).map { makeSong(id: $0, name: "S\($0)") }
        player.playlist = songs
        player.currentIndex = 1 // S2
        player.currentSong = songs[1]

        // 把下标 0 (S1) 拖到下标 2 (S3) 后方，当前正在播放的 S2 索引应从 1 前移为 0
        player.movePlaylistSong(fromIndex: 0, toIndex: 2)
        XCTAssertEqual(player.playlist.map(\.id), [2, 3, 1, 4])
        XCTAssertEqual(player.currentIndex, 0)
        XCTAssertEqual(player.currentSong?.id, 2)

        player.removeFromPlaylist(song: songs[3])
        XCTAssertEqual(player.playlist.map(\.id), [2, 3, 1])
    }

    // MARK: - ImagePipelineManager Local Decode & Cache

    func testImagePipelineManagerDownsamplesLocalFileAndPopulatesMemoryCache() async throws {
        let tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("image_pipeline_phase3_\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let pngURL = tempDir.appendingPathComponent("sample.png")
        let width = 120
        let height = 120
        let colorSpace = CGColorSpaceCreateDeviceRGB()
        guard let ctx = CGContext(
            data: nil,
            width: width,
            height: height,
            bitsPerComponent: 8,
            bytesPerRow: width * 4,
            space: colorSpace,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else {
            XCTFail("Failed to allocate CGContext")
            return
        }
        ctx.setFillColor(red: 0.2, green: 0.6, blue: 0.9, alpha: 1.0)
        ctx.fill(CGRect(x: 0, y: 0, width: width, height: height))
        guard let cgImage = ctx.makeImage(),
              let dest = CGImageDestinationCreateWithURL(pngURL as CFURL, "public.png" as CFString, 1, nil) else {
            XCTFail("Failed to write sample PNG")
            return
        }
        CGImageDestinationAddImage(dest, cgImage, nil)
        XCTAssertTrue(CGImageDestinationFinalize(dest))

        let cacheKey = ImagePipelineManager.cacheKey(for: pngURL.absoluteString, targetSize: 40, scale: 2.0)
        SongThumbnailCache.shared.removeImage(forKey: cacheKey)
        defer { SongThumbnailCache.shared.removeImage(forKey: cacheKey) }

        let loaded = await ImagePipelineManager.shared.loadImage(
            for: pngURL.absoluteString,
            targetSize: 40,
            scale: 2.0
        )
        XCTAssertNotNil(loaded)
        XCTAssertNotNil(SongThumbnailCache.shared.image(forKey: cacheKey))
    }
}
