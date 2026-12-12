//
//  //
//  GlMusicApp.swift
//  glMusic
//
//  Created by go love on 9/25/26.

import SwiftUI
import os
@main
struct GlMusicApp: App {
    @State private var playerManager = PlayerManager()
    @State private var themeManager = ThemeManager.shared
    @State private var languageManager = LanguageManager.shared
    @State private var downloadManager = DownloadManager.shared

    private var menuBarIcon: NSImage {
        if let img = NSImage(named: "MenuBarIcon") {
            let icon = (img.copy() as? NSImage) ?? img
            icon.size = NSSize(width: 18, height: 18)
            icon.isTemplate = false
            return icon
        }
        if let appIcon = NSApplication.shared.applicationIconImage {
            let icon = (appIcon.copy() as? NSImage) ?? appIcon
            icon.size = NSSize(width: 18, height: 18)
            icon.isTemplate = false
            return icon
        }
        return NSImage()
    }

    init() {
        // Preview 或单元测试宿主环境下跳过重型初始化与自动监控，保持启动/测试隔离
        let isPreview = ProcessInfo.processInfo.environment["XCODE_RUNNING_FOR_PREVIEWS"] == "1"
        let isRunningTests = ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] != nil
        guard !isPreview else { return }
        ThinScrollerConfigurator.shared.configureIfNeeded()
        setupURLCache(isRunningTests: isRunningTests)
        if !isRunningTests {
            PerformanceMetricsManager.shared.startMonitoring()
        }
    }

    private func setupURLCache(isRunningTests: Bool) {
        let memoryCapacity = 64 * 1024 * 1024  // 64 MB RAM 高频图片与封面极速缓存
        let diskCapacity = 300 * 1024 * 1024   // 300 MB 磁盘持久缓存
        let cacheDirectory: URL?
        if isRunningTests {
            cacheDirectory = FileManager.default.temporaryDirectory
                .appendingPathComponent("glMusic_tests_\(ProcessInfo.processInfo.processIdentifier)", isDirectory: true)
                .appendingPathComponent("glmusic_image_cache", isDirectory: true)
        } else {
            cacheDirectory = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first?
                .appendingPathComponent("glmusic_image_cache", isDirectory: true)
        }
        let cache = URLCache(
            memoryCapacity: memoryCapacity,
            diskCapacity: diskCapacity,
            directory: cacheDirectory
        )
        URLCache.shared = cache
    }

    var body: some Scene {
        WindowGroup {
            ContentView()
                .environment(playerManager)
                .environment(themeManager)
                .environment(languageManager)
                .environment(downloadManager)
                .environment(\.locale, languageManager.currentLocale)
                .tint(themeManager.accentColor)
                .environment(\.defaultMinListRowHeight, 36)
                .task {
                    await ensureBasicCookie()
                }
                .onAppear {
                    guard ProcessInfo.processInfo.environment["XCODE_RUNNING_FOR_PREVIEWS"] != "1" else { return }
                    DesktopLyricsManager.shared.setup(
                        playerManager: playerManager,
                        themeManager: themeManager
                    )
                    MenuBarIconManager.shared.setup(
                        playerManager: playerManager,
                        themeManager: themeManager,
                        languageManager: languageManager
                    )
                }
        }
        .windowStyle(.hiddenTitleBar)
        .defaultSize(width: 1280, height: 800)
        .commands {
            CommandGroup(replacing: .appInfo) {
                Button("关于 glMusic".localized) {
                    NSApplication.shared.orderFrontStandardAboutPanel(
                        options: [
                            .applicationName: "glMusic",
                            .credits: NSAttributedString(
                                string: "优雅的原生 macOS 网易云音乐播放器".localized,
                                attributes: [
                                    .font: NSFont.systemFont(ofSize: 11),
                                    .foregroundColor: NSColor.secondaryLabelColor
                                ]
                            )
                        ]
                    )
                }

                Button("检查更新...".localized) {
                    Task {
                        await UpdateManager.shared.checkForUpdates(isUserInitiated: true)
                    }
                }
            }

            CommandGroup(replacing: .newItem) {
                Button("导入本地音乐...".localized) {
                    DownloadManager.shared.openFilePickerToImport()
                }
                .keyboardShortcut("o", modifiers: [.command])
            }

            CommandMenu("控制".localized) {
                Button(playerManager.isPlaying ? "暂停".localized : "播放".localized) {
                    playerManager.togglePlay()
                }
                .keyboardShortcut(.space, modifiers: [])

                Button("下一首".localized) {
                    playerManager.next()
                }
                .keyboardShortcut(.rightArrow, modifiers: [.command])

                Button("上一首".localized) {
                    playerManager.previous()
                }
                .keyboardShortcut(.leftArrow, modifiers: [.command])

                Divider()

                Button("调高音量".localized) {
                    playerManager.volume = min(1.0, playerManager.volume + 0.05)
                }
                .keyboardShortcut(.upArrow, modifiers: [.command])

                Button("调低音量".localized) {
                    playerManager.volume = max(0.0, playerManager.volume - 0.05)
                }
                .keyboardShortcut(.downArrow, modifiers: [.command])

                Divider()

                Button(playerManager.isShuffled ? "关闭随机播放".localized : "开启随机播放".localized) {
                    playerManager.toggleShuffle()
                }
                .keyboardShortcut("s", modifiers: [.command, .shift])

                Button("切换循环模式".localized) {
                    playerManager.cycleRepeat()
                }
                .keyboardShortcut("r", modifiers: [.command, .shift])

                Divider()

                Button(playerManager.isCrossfadeEnabled ? "关闭音频平滑交叉渐变".localized : "开启音频平滑交叉渐变".localized) {
                    playerManager.toggleCrossfade()
                }

                let menubarTitle = MenuBarIconManager.shared.isAnimationEnabled
                    ? "关闭状态栏音符律动动效".localized : "开启状态栏音符律动动效".localized
                Button(menubarTitle) {
                    MenuBarIconManager.shared.isAnimationEnabled.toggle()
                }

                Menu("睡眠定时器".localized) {
                    if SleepTimerManager.shared.isActive {
                        Button("关闭定时器".localized) {
                            SleepTimerManager.shared.cancel()
                        }
                        Divider()
                    }
                    Button("15 分钟".localized) {
                        SleepTimerManager.shared.start(option: .minutes(15), player: playerManager)
                    }
                    Button("30 分钟".localized) {
                        SleepTimerManager.shared.start(option: .minutes(30), player: playerManager)
                    }
                    Button("45 分钟".localized) {
                        SleepTimerManager.shared.start(option: .minutes(45), player: playerManager)
                    }
                    Button("60 分钟".localized) {
                        SleepTimerManager.shared.start(option: .minutes(60), player: playerManager)
                    }
                    Divider()
                    Button("播完当前歌曲后停止".localized) {
                        SleepTimerManager.shared.start(option: .endOfSong, player: playerManager)
                    }
                }

                Divider()

                Button(DesktopLyricsManager.shared.isShowing ? "隐藏桌面悬浮歌词".localized : "显示桌面悬浮歌词".localized) {
                    DesktopLyricsManager.shared.toggle()
                }
                .keyboardShortcut("d", modifiers: [.command, .shift])

                Button(DesktopLyricsManager.shared.isLocked ? "解锁桌面歌词".localized : "锁定桌面歌词".localized) {
                    DesktopLyricsManager.shared.toggleLock()
                }
                .keyboardShortcut("l", modifiers: [.command, .shift])
            }

            CommandMenu("主题风格".localized) {
                ForEach(AppTheme.allCases) { theme in
                    Button {
                        themeManager.select(theme)
                    } label: {
                        if themeManager.currentTheme == theme {
                            Text("✓ \(theme.rawValue) (\(theme.englishName))")
                        } else {
                            Text("   \(theme.rawValue) (\(theme.englishName))")
                        }
                    }
                }
            }

            CommandMenu("语言".localized) {
                ForEach(AppLanguage.allCases) { lang in
                    Button {
                        languageManager.select(lang)
                    } label: {
                        if languageManager.currentLanguage == lang {
                            Text("✓ \(lang.displayName)")
                        } else {
                            Text("   \(lang.displayName)")
                        }
                    }
                }
            }
        }
    }

    /// 如果未登录，自动注册游客获取基础 Cookie，避免接口 400 错误
    private func ensureBasicCookie() async {
        guard ProcessInfo.processInfo.environment["XCODE_RUNNING_FOR_PREVIEWS"] != "1",
              ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] == nil else { return }
        guard !NetworkManager.shared.isLoggedIn else { return }
        do {
            try await NetworkManager.shared.registerAnonymous()
            AppLogger.network.debug("游客登录成功，已获取基础 Cookie")
        } catch {
            AppLogger.network.warning("游客登录失败: \(error.localizedDescription, privacy: .public)")
        }
    }
}
