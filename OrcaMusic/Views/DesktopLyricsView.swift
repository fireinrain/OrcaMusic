//
//  DesktopLyricsView.swift
//  OrcaMusic
//
//  Created by go love on 11/10/26.
//

import SwiftUI
import NeteaseCloudMusicAPI

struct DesktopLyricsView: View {
    var manager: DesktopLyricsManager
    @State private var isHovered: Bool = false
    @State private var resizeStartSize: CGSize?

    var body: some View {
        let showControls = (isHovered || manager.isShowingSettings) && !manager.isLocked
        ZStack {
            panelBackground

            DesktopLyricsDisplayArea(manager: manager)
                .allowsHitTesting(false)
                .padding(.horizontal, 24)
                .padding(.top, 14)
                .padding(.bottom, 6)

            // 隔离播控条到独立子视图，避免 player.isPlaying 变化触发整个毛玻璃面板重绘
            if showControls {
                VStack {
                    DesktopHoverControlBar(manager: manager)
                    Spacer()
                }
                .padding(.horizontal, 8)
                .padding(.top, 4)
                .transition(.opacity)
            }

            // MARK: - 右下角窗口尺寸调节拉手 (未锁定且悬停时可见，不改变布局几何)
            VStack {
                Spacer()
                HStack {
                    Spacer()
                    Image(systemName: "arrow.up.left.and.arrow.down.right")
                        .font(.system(size: 10, weight: .bold))
                        .foregroundStyle(.white.opacity(0.75))
                        .frame(width: 22, height: 22)
                        .contentShape(Rectangle())
                        .highPriorityGesture(
                            DragGesture(minimumDistance: 1)
                                .onChanged { gesture in
                                    guard !manager.isLocked, let panel = manager.panel else { return }
                                    if resizeStartSize == nil {
                                        resizeStartSize = panel.frame.size
                                    }
                                    guard let start = resizeStartSize else { return }
                                    let newW = start.width + gesture.translation.width
                                    let newH = start.height - gesture.translation.height
                                    manager.liveResizePanel(newWidth: newW, newHeight: newH)
                                }
                                .onEnded { _ in
                                    resizeStartSize = nil
                                    manager.finishResize()
                                }
                        )
                        .help("按住拖拽可自由调整歌词窗口宽高".localized)
                        .padding(.bottom, 2)
                        .padding(.trailing, 2)
                }
            }
            .opacity(isHovered && !manager.isLocked ? 1 : 0)
            .allowsHitTesting(isHovered && !manager.isLocked)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .onHover { hovering in
            guard !manager.isLocked else {
                if isHovered { isHovered = false }
                return
            }
            withAnimation(.easeInOut(duration: 0.18)) {
                isHovered = hovering
            }
        }
        .onChange(of: manager.isLocked) { _, locked in
            if locked {
                isHovered = false
            }
        }
    }

    // MARK: - 多样化背景样式渲染

    @ViewBuilder
    private var panelBackground: some View {
        switch manager.backgroundStyle {
        case .transparent:
            // 完全透明模式：未悬停时完全不绘制背景，纯文字与阴影浮于桌面；悬停时提供半透明编辑辅助底色
            if isHovered && !manager.isLocked {
                RoundedRectangle(cornerRadius: 18, style: .continuous)
                    .fill(Color.black.opacity(0.32))
                    .overlay(
                        RoundedRectangle(cornerRadius: 18, style: .continuous)
                            .stroke(Color.white.opacity(0.12), lineWidth: 1)
                    )
            } else {
                Color.clear
            }

        case .frosted:
            // 晶透磨砂毛玻璃模式 (默认经典，支持实时透明度调节)
            RoundedRectangle(cornerRadius: 18, style: .continuous)
                .fill(.ultraThinMaterial)
                .overlay(
                    RoundedRectangle(cornerRadius: 18, style: .continuous)
                        .fill(Color.black.opacity(manager.backgroundOpacity))
                )
                .overlay(
                    RoundedRectangle(cornerRadius: 18, style: .continuous)
                        .stroke(Color.white.opacity(isHovered && !manager.isLocked ? 0.22 : 0.08), lineWidth: 1)
                )
                .shadow(color: .black.opacity(0.35), radius: 10, y: 4)

        case .dark:
            // 高对比深黑模式
            RoundedRectangle(cornerRadius: 18, style: .continuous)
                .fill(Color.black.opacity(manager.backgroundOpacity))
                .overlay(
                    RoundedRectangle(cornerRadius: 18, style: .continuous)
                        .stroke(Color.white.opacity(0.15), lineWidth: 1)
                )
                .shadow(color: .black.opacity(0.4), radius: 12, y: 4)

        case .light:
            // 透亮浅白模式
            RoundedRectangle(cornerRadius: 18, style: .continuous)
                .fill(Color.white.opacity(manager.backgroundOpacity))
                .overlay(
                    RoundedRectangle(cornerRadius: 18, style: .continuous)
                        .stroke(Color.black.opacity(0.12), lineWidth: 1)
                )
                .shadow(color: .black.opacity(0.2), radius: 10, y: 4)
        }
    }
}

private struct DesktopHoverControlBar: View {
    var manager: DesktopLyricsManager
    @Environment(PlayerManager.self) private var player
    @Environment(ThemeManager.self) private var themeManager

    var body: some View {
        HStack(spacing: 12) {
            // 拖拽手柄指示
            Image(systemName: "line.3.horizontal")
                .font(.system(size: 11))
                .foregroundStyle(.white.opacity(0.65))
                .help("按住任意空白处或手柄即可拖动窗口".localized)

            Spacer()

            // 快捷播控
            AppleMusicPlaybackButton(
                systemName: "backward.fill",
                fontSize: 13,
                foregroundStyle: .white,
                direction: .backward
            ) {
                player.previous()
            }

            AppleMusicPlaybackButton(
                systemName: player.isPlaying ? "pause.fill" : "play.fill",
                fontSize: 15,
                foregroundStyle: themeManager.accentColor,
                direction: .center,
                isMorphing: true
            ) {
                withAnimation(.easeInOut(duration: 0.2)) {
                    player.togglePlay()
                }
            }

            AppleMusicPlaybackButton(
                systemName: "forward.fill",
                fontSize: 13,
                foregroundStyle: .white,
                direction: .forward
            ) {
                player.next()
            }

            Divider()
                .frame(height: 10)
                .opacity(0.3)

            // 字号调节
            Button { manager.decreaseFontSize() } label: {
                Text("A-")
                    .font(.system(size: 10, weight: .bold))
                    .foregroundStyle(.white.opacity(0.85))
            }
            .buttonStyle(.plain)
            .help("调小字号".localized)

            Button { manager.increaseFontSize() } label: {
                Text("A+")
                    .font(.system(size: 10, weight: .bold))
                    .foregroundStyle(.white.opacity(0.85))
            }
            .buttonStyle(.plain)
            .help("调大字号".localized)

            Divider()
                .frame(height: 10)
                .opacity(0.3)

            // MARK: - 样式与背景调节
            Button {
                manager.toggleSettings()
            } label: {
                Image(systemName: "paintpalette.fill")
                    .font(.system(size: 11))
                    .foregroundStyle(manager.isShowingSettings ? themeManager.accentColor : .white.opacity(0.85))
            }
            .buttonStyle(.plain)
            .help("个性化桌面歌词背景与外观设置".localized)

            // 锁定按钮
            Button {
                manager.lock()
            } label: {
                Image(systemName: "lock.open.fill")
                    .font(.system(size: 11))
                    .foregroundStyle(.white.opacity(0.85))
            }
            .buttonStyle(.plain)
            .help("锁定桌面歌词 (锁定后鼠标穿透不触发任何事件，需在应用内或按 ⇧⌘L 解锁)".localized)

            // 关闭按钮
            Button {
                manager.isShowing = false
            } label: {
                Image(systemName: "xmark.circle.fill")
                    .font(.system(size: 12))
                    .foregroundStyle(.white.opacity(0.75))
            }
            .buttonStyle(.plain)
            .help("隐藏桌面歌词 (⇧⌘D)".localized)
        }
        .padding(.horizontal, 14)
        .padding(.top, 4)
    }
}
