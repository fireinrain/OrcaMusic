//
//  ContentView.swift
//  OrcaMusic
//
//  Created by go love on 9/25/26.
//

import SwiftUI

extension Notification.Name {
    static let OrcaMusicToggleSidebar = Notification.Name("com.OrcaMusic.toggleSidebar")
    static let OrcaMusicOpenAudioSourceSettings = Notification.Name("com.OrcaMusic.openAudioSourceSettings")
    static let OrcaMusicNavigate = Notification.Name("com.OrcaMusic.navigate")
}

/// 侧边栏展开/收起状态持久化与切换辅助
enum SidebarVisibilityPreference {
    static let storageKey = "is_sidebar_collapsed"

    static func load(from defaults: UserDefaults = .standard) -> NavigationSplitViewVisibility {
        defaults.bool(forKey: storageKey) ? .detailOnly : .all
    }

    static func save(
        _ visibility: NavigationSplitViewVisibility,
        to defaults: UserDefaults = .standard
    ) {
        defaults.set(visibility == .detailOnly, forKey: storageKey)
    }

    static func toggled(_ current: NavigationSplitViewVisibility) -> NavigationSplitViewVisibility {
        current == .detailOnly ? .all : .detailOnly
    }
}

/// `.containerBackground(_:for: .window)` 仅支持 macOS 15+；
/// macOS 14 退化为普通材质背景，保留窗口毛玻璃观感。
private struct CompatibleWindowBackgroundModifier: ViewModifier {
    func body(content: Content) -> some View {
        if #available(macOS 15.0, *) {
            content.containerBackground(.thinMaterial, for: .window)
        } else {
            content.background(.thinMaterial)
        }
    }
}

private extension View {
    func compatibleWindowBackground() -> some View {
        modifier(CompatibleWindowBackgroundModifier())
    }
}

struct ContentView: View {
    @Environment(PlayerManager.self) private var player
    @Environment(ThemeManager.self) private var themeManager
    @Environment(LanguageManager.self) private var languageManager
    @AppStorage(SidebarVisibilityPreference.storageKey) private var savedSidebarCollapsed = false
    @State private var isSidebarCollapsed: Bool = UserDefaults.standard.bool(forKey: SidebarVisibilityPreference.storageKey)
    @State private var sidebarWidth: CGFloat = 220
    @State private var titlebarMetrics = WindowTitlebarMetrics()
    @State private var selection: String? = "home"
    @State private var navigationStack: [String] = []
    @State private var isNavigatingBack = false
    @State private var updateManager = UpdateManager.shared
    @State private var showAudioSourceSettings = false

    var body: some View {
        ZStack {
            NavigationSplitView(columnVisibility: .constant(.all)) {
                Sidebar(selection: $selection)
                    .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { sidebarWidth = $0 }
                    .overlay(alignment: .trailing) {
                        SidebarResizeCursorOverlay(width: sidebarWidth, minWidth: 220, maxWidth: 320)
                            .frame(width: 8)
                            .ignoresSafeArea()
                    }
                    .navigationSplitViewColumnWidth(min: 220, ideal: 220, max: 320)
            } detail: {
                Group {
                ZStack {
                    // 详情区底色铺满标题栏区域，不然顶部露一条黑；
                    // 窗口本身已是 thinMaterial，这里用轻量半透明底色避免再叠一层全屏实时模糊
                    Rectangle()
                        .fill(Color(nsColor: .windowBackgroundColor).opacity(0.58))
                        .ignoresSafeArea(.container, edges: .top)
                    // 主题流光氛围背景 (优雅通透，自适应随主题平滑渐变)
                    contentThemeBackground

                    detailView
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                        .safeAreaInset(edge: .top, spacing: 0) {
                            Color.clear
                                .frame(height: 4)
                                .allowsHitTesting(false)
                        }
                        .ignoresSafeArea(.container, edges: .top)
                }
                .safeAreaInset(edge: .bottom, spacing: 0) {
                    // 悬浮胶囊播放栏 (仅在私人 FM 独立沉浸界面下隐藏；全屏歌词切换时随主界面整体淡出，避免 safeAreaInset 销毁与上滑动画冲突)
                    if selection != "personalFm" {
                        PlayerBar(selection: $selection)
                                .padding(.horizontal, 48)
                            .padding(.bottom, 16)
                            .zIndex(99)
                            .transition(.move(edge: .bottom).combined(with: .opacity))
//                            .background{
//                                PlayerBar
//                            }
                    }
                }
                }
                .frame(minWidth: 0, maxWidth: .infinity, maxHeight: .infinity)
            }


            .toolbar(removing: .sidebarToggle)
            .compatibleWindowBackground()
            .toolbarBackground(.hidden, for: .windowToolbar)
            .opacity(player.isShowingLyrics ? 0 : 1)
            .allowsHitTesting(!player.isShowingLyrics)

            // 全屏动效歌词视图 (Apple Music 风格)
            if player.isShowingLyrics {
                LyricsView(selection: $selection)
                    .ignoresSafeArea()
                    .transition(.move(edge: .bottom).combined(with: .opacity))
                    .zIndex(100)
            }

            // 全局快捷键处理 (隐藏按钮)
            keyboardShortcuts
        }
        .frame(minWidth: 1080,minHeight: 620)
        .background(WindowToolbarAccessor(
            accentColor: themeManager.accentColor,
            scrollerRefreshKey: "\(selection ?? "")|\(isSidebarCollapsed)|\(themeManager.currentTheme.rawValue)",
            onVisibilityChanged: { visible in
                player.isMainWindowVisible = visible
            },
            onTitlebarMetricsChanged: { metrics in
                titlebarMetrics = metrics
            }
        ))
        .animation(.easeInOut(duration: 0.25), value: player.isShowingLyrics)
        .animation(.easeInOut(duration: 0.25), value: selection == "personalFm")
        .animation(.easeInOut(duration: 0.25), value: isSidebarCollapsed)
        .onReceive(NotificationCenter.default.publisher(for: .OrcaMusicToggleSidebar)) { _ in
            toggleSidebar()
        }
        .onReceive(NotificationCenter.default.publisher(for: .OrcaMusicOpenAudioSourceSettings)) { _ in
            showAudioSourceSettings = true
        }
        .onReceive(NotificationCenter.default.publisher(for: .OrcaMusicNavigate)) { note in
            if let target = note.object as? String {
                player.isShowingLyrics = false
                selection = target
            }
        }
        .sheet(isPresented: $showAudioSourceSettings) {
            AudioSourceSettingsView()
        }
        .onChange(of: selection) { oldValue, newValue in
            player.updateTimeObserverFrequencyIfNeeded()
            guard !isNavigatingBack else { return }
            if let old = oldValue, old != newValue {
                let topLevelItems: Set<String> = [
                    "home", "personalFm", "daily", "playlistSquare", "chart", "radio",
                    "search", "history", "liked", "downloaded"
                ]
                let isOldDrillDown = old.hasPrefix("playlist_") || old.hasPrefix("album_")
                    || old.hasPrefix("artist_") || old.hasPrefix("radio_")
                if let new = newValue, topLevelItems.contains(new) && !isOldDrillDown {
                    navigationStack.removeAll()
                } else {
                    navigationStack.append(old)
                }
            }
        }
        .sheet(isPresented: $updateManager.showUpdateDialog) {
            UpdateModalView()
        }
        .alert("当前已是最新版本".localized, isPresented: $updateManager.showUpToDateAlert) {
            Button("好".localized, role: .cancel) {}
        } message: {
            Text(String(format: "OrcaMusic v%@ 已经是最新版本。".localized, updateManager.currentVersion))
        }
        .task {
            guard ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] == nil else { return }
            // 如果启动时侧边栏处于收起状态，确保已登录用户的红心歌曲列表仍会及时加载
            if isSidebarCollapsed && NetworkManager.shared.isLoggedIn && player.likedSongIds.isEmpty {
                if let profile = try? await NetworkManager.shared.loginStatus(),
                   let uid = profile.userId {
                    await player.loadLikedSongs(uid: uid)
                }
            }
            // 延迟 1.5 秒启动更新检查，避免影响应用启动时的首屏渲染
            try? await Task.sleep(for: .seconds(1.5))
            await updateManager.checkForUpdates(isUserInitiated: false)
        }
    }

    // MARK: - Ambient Theme Background

    @ViewBuilder
    private var contentThemeBackground: some View {
        if !player.isShowingLyrics {
            NightBokehBackground()
        }
    }

    // MARK: - Navigation

    private func toggleSidebar() {
        guard !player.isShowingLyrics else { return }
        withAnimation(.easeInOut(duration: 0.25)) {
            isSidebarCollapsed.toggle()
        }
        savedSidebarCollapsed = isSidebarCollapsed
    }

    private func goBack() {
        isNavigatingBack = true
        withAnimation(.easeInOut(duration: 0.2)) {
            if let prev = navigationStack.popLast() {
                selection = prev
            } else {
                selection = "home"
            }
        }
        DispatchQueue.main.async {
            isNavigatingBack = false
        }
    }

    // MARK: - Detail Routing

    @ViewBuilder
    private var detailView: some View {
        switch selection {
        case "home":
            HomeView(selection: $selection)
        case "personalFm":
            PersonalFMView(selection: $selection)
        case "daily":
            DailyRecommendView()
        case "playlistSquare":
            PlaylistSquareView(selection: $selection)
        case "chart":
            BrowseView(selection: $selection)
        case "radio":
            RadioView(selection: $selection)
        case "search":
            SearchView()
        case "history":
            HistoryView(selection: $selection)
        case "liked":
            LikedSongsView()
        case "artists":
            ArtistsView(selection: $selection)
        case "albums":
            AlbumsView(selection: $selection)
        case "songs":
            SongsView()
        case "downloaded":
            DownloadedSongsView()
        default:
            if let sel = selection {
                if sel.hasPrefix("playlist_custom_") {
                    let id = sel.replacingOccurrences(of: "playlist_custom_", with: "")
                    CustomPlaylistDetailView(playlistId: id, onBack: {
                        goBack()
                    }, onDelete: {
                        goBack()
                    })
                    .id("playlist_custom_\(id)")
                } else if sel.hasPrefix("playlist_"),
                   let id = Int(sel.replacingOccurrences(of: "playlist_", with: "")) {
                    PlaylistDetailView(playlistId: id, onBack: {
                        goBack()
                    })
                    .id("playlist_\(id)")
                } else if sel.hasPrefix("album_"),
                          let id = Int(sel.replacingOccurrences(of: "album_", with: "")) {
                    AlbumDetailView(albumId: id, onBack: {
                        goBack()
                    })
                    .id("album_\(id)")
                } else if sel.hasPrefix("artist_"),
                          let id = Int(sel.replacingOccurrences(of: "artist_", with: "")) {
                    ArtistDetailView(artistId: id, selection: $selection, onBack: {
                        goBack()
                    })
                    .id("artist_\(id)")
                } else if sel.hasPrefix("radio_"),
                          let id = Int(sel.replacingOccurrences(of: "radio_", with: "")) {
                    RadioDetailView(radioId: id, onBack: {
                        goBack()
                    })
                    .id("radio_\(id)")
                } else {
                    HomeView(selection: $selection)
                }
            } else {
                HomeView(selection: $selection)
            }
        }
    }

    // MARK: - Keyboard Shortcuts

    private var keyboardShortcuts: some View {
        Button("返回上一级".localized) { goBack() }
            .keyboardShortcut("[", modifiers: [.command])
            .frame(width: 0, height: 0)
            .opacity(0)
            // 隐藏按钮不做 Tab 停靠点，否则焦点框会消失
            .focusable(false)
            .accessibilityHidden(true)
    }
}

#Preview {
    ContentView()
        .environment(PlayerManager())
        .environment(ThemeManager.shared)
        .environment(LanguageManager.shared)
        .environment(DownloadManager.shared)
}

// MARK: - Sidebar Toggle Button

private struct SidebarToggleButton: View {
    let isCollapsed: Bool
    let action: () -> Void
    @Environment(ThemeManager.self) private var themeManager
    @Environment(LanguageManager.self) private var languageManager
    @State private var isHovered = false

    var body: some View {
        let tooltip = isCollapsed ? "展开侧边栏 (⌥⌘S)".localized : "收起侧边栏 (⌥⌘S)".localized
        let label = isCollapsed ? "展开侧边栏".localized : "收起侧边栏".localized

        Button(action: action) {
            Image(systemName: "sidebar.left")
                .font(.system(size: 13.5, weight: isHovered ? .semibold : .medium))
                .foregroundStyle(isHovered ? themeManager.accentColor : Color.secondary)
                .frame(
                    width: WindowTitlebarMetrics.toggleButtonWidth,
                    height: WindowTitlebarMetrics.toggleButtonHeight
                )
                .background {
                    if isHovered {
                        RoundedRectangle(cornerRadius: 6, style: .continuous)
                            .fill(themeManager.tintColor)
                    } else if isCollapsed {
                        RoundedRectangle(cornerRadius: 6, style: .continuous)
                            .fill(.ultraThinMaterial)
                    }
                }
                .overlay {
                    if isCollapsed || isHovered {
                        RoundedRectangle(cornerRadius: 6, style: .continuous)
                            .stroke(
                                isHovered
                                    ? themeManager.accentColor.opacity(0.28)
                                    : Color.primary.opacity(0.08),
                                lineWidth: 0.5
                            )
                    }
                }
                .contentShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
        }
        .buttonStyle(.plain)
        .onHover { hovering in
            withAnimation(.easeInOut(duration: 0.15)) {
                isHovered = hovering
            }
        }
        .help(tooltip)
        .accessibilityLabel(label)
    }
}

/// 在侧边栏右边缘提供与 Apple Music 一致的 columnResize 指针（最小宽 `|→`、最大宽 `←|`、中间 `←|→`）
private struct SidebarResizeCursorOverlay: NSViewRepresentable {
    let width: CGFloat
    let minWidth: CGFloat
    let maxWidth: CGFloat

    func makeNSView(context: Context) -> CursorOverlayView {
        let view = CursorOverlayView()
        view.updateDirection(width: width, minWidth: minWidth, maxWidth: maxWidth)
        return view
    }

    func updateNSView(_ nsView: CursorOverlayView, context: Context) {
        nsView.updateDirection(width: width, minWidth: minWidth, maxWidth: maxWidth)
    }

    final class CursorOverlayView: NSView {
        private var currentCursor: NSCursor = .resizeLeftRight

        override func hitTest(_ point: NSPoint) -> NSView? {
            // 让拖拽事件直接穿透到底层 NSSplitView 分隔条
            nil
        }

        func updateDirection(width: CGFloat, minWidth: CGFloat, maxWidth: CGFloat) {
            let next: NSCursor
            if #available(macOS 15.0, *) {
                if width <= minWidth + 0.5 {
                    next = .columnResize(directions: .right)
                } else if width >= maxWidth - 0.5 {
                    next = .columnResize(directions: .left)
                } else {
                    next = .columnResize(directions: .all)
                }
            } else {
                if width <= minWidth + 0.5 {
                    next = .resizeRight
                } else if width >= maxWidth - 0.5 {
                    next = .resizeLeft
                } else {
                    next = .resizeLeftRight
                }
            }
            if next !== currentCursor {
                currentCursor = next
                window?.invalidateCursorRects(for: self)
            }
        }

        override func resetCursorRects() {
            addCursorRect(bounds, cursor: currentCursor)
        }
    }
}
