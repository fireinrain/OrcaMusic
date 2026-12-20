import SwiftUI

// MARK: - Isolated Lyrics Scroll Area (核心歌词滚动容器，独立管理用户滚动/自动对齐/回到播放状态)

struct LyricsScrollAreaView: View {
    @Environment(PlayerManager.self) private var player
    private var styleManager = LyricsStyleManager.shared
    @State private var isUserScrolling = false
    @State private var isMouseInLyricsArea = false
    @State private var userScrollResumeTask: Task<Void, Never>?
    @State private var initialScrollTask: Task<Void, Never>?
    @State private var songScrollTask: Task<Void, Never>?
    @State private var scrollThrottle = ScrollThrottleState()
    @State private var scrollMonitor: Any?

    var body: some View {
        GeometryReader { geo in
            let viewportHeight = geo.size.height
            // 垂直居中边距：首行与尾行均能完全居中于屏幕视口正中间 (仿 Apple Music 沉浸式视效)
            let verticalInset = max(80, (viewportHeight - 50) / 2)

            ScrollViewReader { proxy in
                ZStack(alignment: .bottomTrailing) {
                    ScrollView(showsIndicators: false) {
                        LazyVStack(
                            alignment: styleManager.alignment.horizontalAlignment,
                            spacing: styleManager.fontSize.lineSpacing
                        ) {
                            if player.isLoadingLyrics {
                                HStack(spacing: 8) {
                                    ProgressView()
                                        .controlSize(.small)
                                    Text("正在加载歌词...".localized)
                                        .font(.system(size: styleManager.fontSize.inactiveFontSize))
                                        .foregroundStyle(.white.opacity(0.6))
                                }
                                .frame(
                                    maxWidth: .infinity,
                                    minHeight: max(200, viewportHeight * 0.5),
                                    alignment: .center
                                )
                            } else if player.lyrics.isEmpty {
                                VStack(spacing: 10) {
                                    Image(systemName: "quote.bubble")
                                        .font(.system(size: 32))
                                        .foregroundStyle(.white.opacity(0.3))
                                    Text("纯音乐，请欣赏".localized)
                                        .font(.system(size: 16, weight: .medium))
                                        .foregroundStyle(.white.opacity(0.6))
                                }
                                .frame(
                                    maxWidth: .infinity,
                                    minHeight: max(200, viewportHeight * 0.5),
                                    alignment: .center
                                )
                            } else {
                                ForEach(player.lyrics.indexed()) { item in
                                    let isActive = item.index == player.currentLyricIndex

                                    LyricLineRowView(
                                        line: item.element,
                                        isActive: isActive,
                                        animationMode: styleManager.animationMode,
                                        alignment: styleManager.alignment,
                                        fontSize: styleManager.fontSize,
                                        isTranslationEnabled: styleManager.isTranslationEnabled,
                                        isDepthBlurEnabled: styleManager.isDepthBlurEnabled,
                                        onSeek: {
                                            player.seek(to: item.element.time)
                                        }
                                    )
                                    .equatable()
                                    .id(item.element.id)
                                }
                            }
                        }
                        .frame(maxWidth: .infinity, alignment: styleManager.alignment.frameAlignment)
                        .padding(.top, verticalInset)
                        .padding(.bottom, verticalInset)
                        .padding(.horizontal, 24)
                    }

                    // 悬浮在右下角的“回到正在播放”胶囊按钮（仿 Apple Music 质感）
                    if isUserScrolling {
                        Button {
                            userScrollResumeTask?.cancel()
                            withAnimation(.easeInOut(duration: 0.45)) {
                                isUserScrolling = false
                                scrollToCurrentActive(proxy: proxy)
                            }
                        } label: {
                            HStack(spacing: 6) {
                                Image(systemName: "arrow.down.to.line.compact")
                                    .font(.system(size: 11, weight: .bold))
                                Text("回到正在播放".localized)
                                    .font(.system(size: 11, weight: .medium))
                            }
                            .padding(.horizontal, 14)
                            .padding(.vertical, 7)
                            .background(.ultraThinMaterial, in: Capsule())
                            .overlay(Capsule().stroke(Color.white.opacity(0.25), lineWidth: 0.8))
                            .foregroundStyle(.white)
                            .shadow(color: .black.opacity(0.35), radius: 8, y: 4)
                        }
                        .buttonStyle(.plain)
                        .transition(.opacity.combined(with: .scale(scale: 0.9)))
                        .padding(.bottom, 28)
                        .padding(.trailing, 28)
                    }
                }
                .onHover { inArea in
                    isMouseInLyricsArea = inArea
                }
                .onAppear {
                    if let existingMonitor = scrollMonitor {
                        NSEvent.removeMonitor(existingMonitor)
                        scrollMonitor = nil
                    }
                    scrollMonitor = NSEvent.addLocalMonitorForEvents(matching: .scrollWheel) { event in
                        if isMouseInLyricsArea {
                            notifyUserScrolled(proxy: proxy)
                        }
                        return event
                    }
                    initialScrollTask?.cancel()
                    initialScrollTask = Task { @MainActor in
                        try? await Task.sleep(for: .milliseconds(60))
                        guard !Task.isCancelled else { return }
                        if player.lyrics.indices.contains(player.currentLyricIndex) {
                            let activeId = player.lyrics[player.currentLyricIndex].id
                            withAnimation(.easeInOut(duration: 0.35)) {
                                proxy.scrollTo(activeId, anchor: .center)
                            }
                        }
                    }
                }
                .onDisappear {
                    if let monitor = scrollMonitor {
                        NSEvent.removeMonitor(monitor)
                        scrollMonitor = nil
                    }
                    userScrollResumeTask?.cancel()
                    userScrollResumeTask = nil
                    initialScrollTask?.cancel()
                    initialScrollTask = nil
                    songScrollTask?.cancel()
                    songScrollTask = nil
                }
                .onChange(of: player.currentLyricIndex) {
                    if !isUserScrolling && player.lyrics.indices.contains(player.currentLyricIndex) {
                        let activeId = player.lyrics[player.currentLyricIndex].id
                        withAnimation(.easeInOut(duration: 0.45)) {
                            proxy.scrollTo(activeId, anchor: .center)
                        }
                    }
                }
                .onChange(of: player.currentSong?.id) {
                    isUserScrolling = false
                    songScrollTask?.cancel()
                    songScrollTask = Task { @MainActor in
                        try? await Task.sleep(for: .milliseconds(80))
                        guard !Task.isCancelled else { return }
                        if player.lyrics.indices.contains(player.currentLyricIndex) {
                            let activeId = player.lyrics[player.currentLyricIndex].id
                            withAnimation(.easeInOut(duration: 0.35)) {
                                proxy.scrollTo(activeId, anchor: .center)
                            }
                        }
                    }
                }
                .onChange(of: player.lyrics.count) {
                    if !isUserScrolling && player.lyrics.indices.contains(player.currentLyricIndex) {
                        let activeId = player.lyrics[player.currentLyricIndex].id
                        withAnimation(.easeInOut(duration: 0.35)) {
                            proxy.scrollTo(activeId, anchor: .center)
                        }
                    }
                }
            }
        }
    }

    private func notifyUserScrolled(proxy: ScrollViewProxy) {
        let now = CACurrentMediaTime()
        guard now - scrollThrottle.lastNotifyTime > 0.25 else { return }
        scrollThrottle.lastNotifyTime = now

        if !isUserScrolling {
            withAnimation(.easeInOut(duration: 0.2)) {
                isUserScrolling = true
            }
        }

        userScrollResumeTask?.cancel()
        userScrollResumeTask = Task {
            try? await Task.sleep(for: .seconds(4.0))
            guard !Task.isCancelled else { return }
            withAnimation(.easeInOut(duration: 0.4)) {
                isUserScrolling = false
                scrollToCurrentActive(proxy: proxy)
            }
        }
    }

    private func scrollToCurrentActive(proxy: ScrollViewProxy) {
        guard player.lyrics.indices.contains(player.currentLyricIndex) else { return }
        let activeId = player.lyrics[player.currentLyricIndex].id
        withAnimation(.easeInOut(duration: 0.45)) {
            proxy.scrollTo(activeId, anchor: .center)
        }
    }
}


// MARK: - Isolated Lyric Line Row View (消除全列表重复重绘与高斯模糊突发开销，支持 Equatable 快速跳过)

private struct LyricLineRowView: View, Equatable {
    @Environment(ThemeManager.self) private var themeManager
    let line: LyricLine
    let isActive: Bool
    let animationMode: LyricsAnimationMode
    let alignment: LyricsAlignment
    let fontSize: LyricsFontSize
    let isTranslationEnabled: Bool
    let isDepthBlurEnabled: Bool
    let onSeek: () -> Void
    @State private var isHovered = false

    static func == (lhs: LyricLineRowView, rhs: LyricLineRowView) -> Bool {
        lhs.line.id == rhs.line.id &&
        lhs.line.text == rhs.line.text &&
        lhs.line.translation == rhs.line.translation &&
        lhs.isActive == rhs.isActive &&
        lhs.animationMode == rhs.animationMode &&
        lhs.alignment == rhs.alignment &&
        lhs.fontSize == rhs.fontSize &&
        lhs.isTranslationEnabled == rhs.isTranslationEnabled &&
        lhs.isDepthBlurEnabled == rhs.isDepthBlurEnabled
    }

    var body: some View {
        let font = Font.system(
            size: isActive ? fontSize.activeFontSize : fontSize.inactiveFontSize,
            weight: isActive ? .bold : .medium
        )
        // 景深感知采用平滑对比度衰减 (与 Apple Music 设计一致，0 GPU 卷积滤镜损耗，且仅活跃行变化)
        let depthOpacity: Double = {
            if isActive { return 1.0 }
            if isHovered { return 0.85 }
            return isDepthBlurEnabled ? 0.30 : 0.45
        }()

        VStack(alignment: alignment.horizontalAlignment, spacing: 4) {
            if isActive && animationMode == .karaoke {
                // 仅活跃行独立订阅 currentTime 扫光，99% 普通行 0 CPU 损耗
                ActiveKaraokeLyricLineView(
                    line: line,
                    font: font,
                    textAlignment: alignment.textAlignment,
                    inactiveColor: isHovered ? Color.white.opacity(0.85) : Color.white.opacity(depthOpacity)
                )
                .scaleEffect(
                    1.025,
                    anchor: alignment == .center ? .center : .leading
                )
            } else {
                Text(line.text)
                    .font(font)
                    .multilineTextAlignment(alignment.textAlignment)
                    .foregroundStyle(
                        isActive
                            ? AnyShapeStyle(themeManager.lyricSoftGradient)
                            : AnyShapeStyle(isHovered ? Color.white.opacity(0.85) : Color.white.opacity(depthOpacity))
                    )
                    .scaleEffect(
                        isActive ? 1.02 : 1.0,
                        anchor: alignment == .center ? .center : .leading
                    )
            }

            if isTranslationEnabled, let trans = line.translation, !trans.isEmpty {
                Text(trans)
                    .font(.system(
                        size: isActive
                            ? fontSize.activeTranslationSize
                            : fontSize.inactiveTranslationSize,
                        weight: .medium
                    ))
                    .multilineTextAlignment(alignment.textAlignment)
                    .foregroundStyle(
                        isActive
                            ? Color.white.opacity(0.85)
                            : (isHovered ? Color.white.opacity(0.65) : Color.white.opacity(depthOpacity * 0.75))
                    )
            }
        }
        .frame(maxWidth: .infinity, alignment: alignment.frameAlignment)
        .contentShape(Rectangle())
        .onHover { isHovering in
            if isHovered != isHovering {
                isHovered = isHovering
            }
        }
        .onTapGesture {
            onSeek()
        }
        .padding(.vertical, 2)
    }
}

// MARK: - 仅活跃行独立监听播放进度 (彻底与普通行隔离，消除全列表每 100ms 重绘)

private struct ActiveKaraokeLyricLineView: View {
    @Environment(PlayerManager.self) private var player
    let line: LyricLine
    let font: Font
    let textAlignment: TextAlignment
    let inactiveColor: Color

    var body: some View {
        let offsetSec = LyricsStyleManager.shared.lyricOffsetMs / 1000.0
        let rawProgress = line.progress(at: max(0, player.currentTime - offsetSec))
        let lineProgress = (rawProgress > 0 && rawProgress < 1) ? (rawProgress * 200).rounded() / 200 : rawProgress
        KaraokeLyricLineView(
            text: line.text,
            isActive: true,
            progress: lineProgress,
            font: font,
            textAlignment: textAlignment,
            inactiveColor: inactiveColor
        )
    }
}

private final class ScrollThrottleState {
    var lastNotifyTime: TimeInterval = 0
}

#if DEBUG
#Preview("歌词布局测试") {
    let player = LyricsPreviewData.makePlayer()

    LyricsView()
        .environment(player)
        .environment(ThemeManager.shared)
        .environment(LanguageManager.shared)
        .frame(width: 1200, height: 760)
}
#endif
