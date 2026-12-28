//
//  DesktopLyricsView.swift
//  OrcaMusic
//
//  Created by go love on 11/10/26.
//

import SwiftUI
import AppKit
import NeteaseCloudMusicAPI

struct DesktopLyricsView: View {
    var manager: DesktopLyricsManager
    @State private var isHovered: Bool = false
    @State private var resizeStartSize: CGSize?

    var body: some View {
        // 按钮一直显示（磨砂半透明）；锁定时两种背景都全隐藏、鼠标穿透
        let showControls = !manager.isLocked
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
                .opacity(manager.backgroundStyle == .frosted ? 0.5 : 1.0)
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
        // 裁掉毛玻璃材质在四角溢出的尖角，阴影放在裁剪外按圆角形状投
        .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
        // SwiftUI onHover 在非激活悬浮面板里不触发，改用原生 tracking area 检测进出
        .background(
            HoverTrackingView { hovering in
                guard !manager.isLocked else {
                    if isHovered { isHovered = false }
                    return
                }
                withAnimation(.easeInOut(duration: 0.18)) {
                    isHovered = hovering
                }
            }
        )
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
            // 磨砂：原生 NSVisualEffectView 背景模糊（SwiftUI material 在悬浮面板里四角溢出尖角且裁不掉）
            FrostedBackgroundView()
                .overlay(
                    RoundedRectangle(cornerRadius: 18, style: .continuous)
                        .fill(Color.black.opacity(0.12))
                )
                .overlay(
                    RoundedRectangle(cornerRadius: 18, style: .continuous)
                        .stroke(Color.white.opacity(isHovered && !manager.isLocked ? 0.22 : 0.08), lineWidth: 1)
                )
        }
    }
}

private struct FrostedBackgroundView: NSViewRepresentable {
    func makeNSView(context: Context) -> NSVisualEffectView {
        let view = NSVisualEffectView()
        view.material = .hudWindow
        view.blendingMode = .behindWindow
        view.state = .active
        view.appearance = NSAppearance(named: .darkAqua)
        view.wantsLayer = true
        view.layer?.cornerRadius = 18
        view.layer?.cornerCurve = .continuous
        view.layer?.masksToBounds = true
        return view
    }

    func updateNSView(_ view: NSVisualEffectView, context: Context) {}
}

private struct HoverTrackingView: NSViewRepresentable {
    let onHover: (Bool) -> Void

    func makeNSView(context: Context) -> TrackingNSView {
        let view = TrackingNSView()
        view.onHover = onHover
        return view
    }

    func updateNSView(_ view: TrackingNSView, context: Context) {
        view.onHover = onHover
    }

    final class TrackingNSView: NSView {
        var onHover: ((Bool) -> Void)?
        private var trackingArea: NSTrackingArea?

        override func hitTest(_ point: NSPoint) -> NSView? { nil }

        override func updateTrackingAreas() {
            super.updateTrackingAreas()
            if let trackingArea { removeTrackingArea(trackingArea) }
            let area = NSTrackingArea(
                rect: bounds,
                options: [.mouseEnteredAndExited, .activeAlways, .inVisibleRect],
                owner: self,
                userInfo: nil
            )
            addTrackingArea(area)
            trackingArea = area
        }

        override func mouseEntered(with event: NSEvent) { onHover?(true) }
        override func mouseExited(with event: NSEvent) { onHover?(false) }
    }
}

private struct DesktopHoverControlBar: View {
    var manager: DesktopLyricsManager
    @Environment(PlayerManager.self) private var player
    @Environment(ThemeManager.self) private var themeManager

    private var lockedOnly: Bool { false }

    var body: some View {
        HStack(spacing: 12) {
            // 拖拽手柄指示
            Image(systemName: "line.3.horizontal")
                .font(.system(size: 11))
                .foregroundStyle(.white.opacity(0.65))
                .help("按住任意空白处或手柄即可拖动窗口".localized)
                .opacity(lockedOnly ? 0 : 1)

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
            .opacity(lockedOnly ? 0 : 1)
            .allowsHitTesting(!lockedOnly)

            // 悬浮面板里 symbolEffect 形态演变会卡住不换图标，桌面歌词这里不用动效、按状态重建
            AppleMusicPlaybackButton(
                systemName: player.isPlaying ? "pause.fill" : "play.fill",
                fontSize: 15,
                foregroundStyle: themeManager.accentColor,
                direction: .center
            ) {
                player.togglePlay()
            }
            .frame(width: 18, height: 18)
            .opacity(lockedOnly ? 0 : 1)
            .allowsHitTesting(!lockedOnly)
            .id(player.isPlaying)

            AppleMusicPlaybackButton(
                systemName: "forward.fill",
                fontSize: 13,
                foregroundStyle: .white,
                direction: .forward
            ) {
                player.next()
            }
            .opacity(lockedOnly ? 0 : 1)
            .allowsHitTesting(!lockedOnly)

            Divider()
                .frame(height: 10)
                .opacity(lockedOnly ? 0 : 0.3)

            // 字号调节
            Button { manager.decreaseFontSize() } label: {
                Text("A-")
                    .font(.system(size: 10, weight: .bold))
                    .foregroundStyle(.white.opacity(0.85))
            }
            .buttonStyle(.plain)
            .help("调小字号".localized)
            .opacity(lockedOnly ? 0 : 1)
            .allowsHitTesting(!lockedOnly)

            Button { manager.increaseFontSize() } label: {
                Text("A+")
                    .font(.system(size: 10, weight: .bold))
                    .foregroundStyle(.white.opacity(0.85))
            }
            .buttonStyle(.plain)
            .help("调大字号".localized)
            .opacity(lockedOnly ? 0 : 1)
            .allowsHitTesting(!lockedOnly)

            Divider()
                .frame(height: 10)
                .opacity(lockedOnly ? 0 : 0.3)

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
            .opacity(lockedOnly ? 0 : 1)
            .allowsHitTesting(!lockedOnly)

            // 锁定按钮
            Button {
                manager.toggleLock()
            } label: {
                Image(systemName: manager.isLocked ? "lock.fill" : "lock.open.fill")
                    .font(.system(size: 11))
                    .foregroundStyle(manager.isLocked ? themeManager.accentColor : .white.opacity(0.85))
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
            .opacity(lockedOnly ? 0 : 1)
            .allowsHitTesting(!lockedOnly)
        }
        .frame(height: 20)
        .animation(.easeInOut(duration: 0.18), value: lockedOnly)
        .padding(.horizontal, 14)
        .padding(.top, 4)
    }
}
