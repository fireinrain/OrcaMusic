//
//  //
//  OrcaMusicApp.swift
//  OrcaMusic
//
//  Created by go love on 9/25/26.

import SwiftUI
import os
@main
struct OrcaMusicApp: App {
    @State private var playerManager = PlayerManager()
    @State private var themeManager = ThemeManager.shared
    @State private var languageManager = LanguageManager.shared
    @State private var downloadManager = DownloadManager.shared
    @AppStorage(SidebarVisibilityPreference.storageKey) private var isSidebarCollapsed = false

    init() {
        guard !AppPaths.isPreview else { return }
        setupURLCache()
        // 启动即初始化音源管理器，把换源配置同步给 NetworkManager
        // （否则没打开过音源设置页时换源一直是关闭状态）
        Task { @MainActor in _ = AudioSourceManager.shared }
        // 菜单播放快捷键在文本编辑时让给输入框（Apple Music 行为）
        Task { @MainActor in KeyboardShortcutGuard.shared.install() }
        if !AppPaths.isRunningTests {
            PerformanceMetricsManager.shared.startMonitoring()
        }
    }

    private func setupURLCache() {
        URLCache.shared = URLCache(
            memoryCapacity: 64 * 1024 * 1024,
            diskCapacity: 300 * 1024 * 1024,
            directory: AppPaths.cacheSubdirectory("orcamusic_image_cache")
        )
    }

    var body: some Scene {
        // 单窗口场景：状态栏按钮可用 openWindow(id:) 唤醒主界面，
        // 窗口被最小化时系统会负责还原（AppKit deminiaturize 在 App 非前台时常被吞）
        Window("OrcaMusic", id: "main") {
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
                Button("关于 OrcaMusic".localized) {
                    NSApplication.shared.orderFrontStandardAboutPanel(
                        options: [
                            .applicationName: "OrcaMusic",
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

            CommandGroup(replacing: .appSettings) {
                Button("音源与试听设置...".localized) {
                    NotificationCenter.default.post(name: .OrcaMusicOpenAudioSourceSettings, object: nil)
                }
                .keyboardShortcut(",", modifiers: [.command])
            }

            CommandGroup(replacing: .newItem) {
                Button("导入本地音乐...".localized) {
                    DownloadManager.shared.openFilePickerToImport()
                }
                .keyboardShortcut("o", modifiers: [.command])
            }

            // 与 Apple Music 一致：侧边栏固定不可折叠，移除无效的 Hide/Show Sidebar 菜单项
            CommandGroup(replacing: .sidebar) {}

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

                Button(playerManager.isShowingLyrics ? "隐藏歌词".localized : "显示歌词".localized) {
                    withAnimation(.easeInOut(duration: 0.25)) {
                        playerManager.isShowingLyrics.toggle()
                    }
                }
                .keyboardShortcut("l", modifiers: [.command, .option])

                Button(playerManager.isShowingQueue ? "关闭播放队列".localized : "打开播放队列".localized) {
                    playerManager.isShowingQueue.toggle()
                }
                .keyboardShortcut("u", modifiers: [.command, .option])

                Button("搜索".localized) {
                    NotificationCenter.default.post(name: .OrcaMusicNavigate, object: "search")
                }
                .keyboardShortcut("f", modifiers: [.command])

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
                    ForEach(SleepTimerOption.minutePresets, id: \.self) { mins in
                        Button(SleepTimerOption.minutes(mins).title) {
                            SleepTimerManager.shared.start(option: .minutes(mins), player: playerManager)
                        }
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
                            Text("✓ \(theme.localizedName)")
                        } else {
                            Text("   \(theme.localizedName)")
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
