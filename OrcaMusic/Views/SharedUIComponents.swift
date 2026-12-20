//
//  SharedUIComponents.swift
//  OrcaMusic
//
//  Unified, high-performance reusable SwiftUI components & helpers.
//

import SwiftUI
import AppKit
import os

// MARK: - Shared Formatting & Cached Formatters

@MainActor
enum SharedFormatters {
    private static let dayNumberFormatter: DateFormatter = {
        let f = DateFormatter()
        f.dateFormat = "d"
        return f
    }()

    private static let weekdayFormatter: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "zh_CN")
        f.dateFormat = "EEEE"
        return f
    }()

    static var todayDayNumber: String { dayNumberFormatter.string(from: Date()) }
    static var todayWeekday: String { weekdayFormatter.string(from: Date()) }

    nonisolated static func playCount(_ count: Int) -> String {
        if count >= 100_000_000 { return String(format: "%.1f亿", Double(count) / 100_000_000) }
        if count >= 10_000 { return String(format: "%.1f万", Double(count) / 10_000) }
        return "\(count)"
    }
}

// MARK: - Generic Timed In-Memory Cache

@MainActor
final class TimedMemoryCache<Payload> {
    private var entry: (payload: Payload, timestamp: Date)?
    private let ttl: TimeInterval

    init(ttl: TimeInterval) {
        self.ttl = ttl
    }

    var cached: Payload? { entry?.payload }

    var isFresh: Bool {
        guard let entry else { return false }
        return Date().timeIntervalSince(entry.timestamp) < ttl
    }

    func save(_ payload: Payload) {
        entry = (payload, Date())
    }
}

// MARK: - Shared Playlist Quick-Play Helper

extension PlayerManager {
    func loadAndPlayPlaylist(id: Int, limit: Int = 50) async {
        do {
            let songs = try await NetworkManager.shared.playlistTracks(id: id, limit: limit)
            if !songs.isEmpty {
                playAll(songs)
            }
        } catch {
            AppLogger.ui.error("加载歌单失败 (id=\(id)): \(error.localizedDescription, privacy: .public)")
        }
    }
}

// MARK: - Unified Square Media Card (Playlist / Chart / Album / Radio Station)

struct SquareMediaCard<Footer: View>: View {
    let coverURL: String?
    var placeholderIcon: String = "music.note.list"
    var targetSize: CGFloat = 170
    var fixedWidth: CGFloat? = 170
    var playCountBadge: Int?
    var isFocused: Bool = false
    var hoverDelayMs: UInt64 = 45
    var onSelect: (() -> Void)?
    var onPlay: (() async -> Void)?
    @ViewBuilder let footer: () -> Footer

    @Environment(ThemeManager.self) private var themeManager
    @State private var isHovering = false
    @State private var isPlayHovering = false
    @State private var isLoadingPlay = false
    @State private var hoverDebounceTask: Task<Void, Never>?

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            ZStack(alignment: .bottomTrailing) {
                Button {
                    onSelect?()
                } label: {
                    CachedAsyncCoverView(
                        urlString: coverURL,
                        placeholderIcon: placeholderIcon,
                        targetSize: targetSize,
                        cornerRadius: 10,
                        cancelOnDisappear: true,
                        fixedSize: fixedWidth != nil
                    )
                    .frame(width: fixedWidth, height: fixedWidth)
                    .overlay {
                        if isFocused {
                            RoundedRectangle(cornerRadius: 10)
                                .stroke(themeManager.accentColor, lineWidth: 2.5)
                        }
                    }
                }
                .buttonStyle(.plain)
                .overlay(alignment: .bottomLeading) {
                    if let count = playCountBadge {
                        HStack(spacing: 3) {
                            Image(systemName: "play.fill").font(.system(size: 8))
                            Text(SharedFormatters.playCount(count)).font(.system(size: 10, weight: .medium))
                        }
                        .foregroundStyle(.white)
                        .padding(.horizontal, 6)
                        .padding(.vertical, 3)
                        .background(.black.opacity(0.55), in: Capsule())
                        .padding(8)
                        .allowsHitTesting(false)
                    }
                }

                // 仅在悬停/聚焦/加载时挂载快捷播放按钮，消除未悬停卡片的常驻离屏阴影开销
                if onPlay != nil && (isHovering || isFocused || isLoadingPlay) {
                    Button {
                        guard !isLoadingPlay, let onPlay else { return }
                        isLoadingPlay = true
                        Task { @MainActor in
                            await onPlay()
                            isLoadingPlay = false
                        }
                    } label: {
                        ZStack {
                            Circle()
                                .fill(themeManager.accentColor)
                                .frame(width: 38, height: 38)
                                .shadow(color: .black.opacity(0.32), radius: 5, y: 2)

                            if isLoadingPlay {
                                ProgressView().controlSize(.small).tint(.white)
                            } else {
                                Image(systemName: "play.fill")
                                    .font(.system(size: 14, weight: .bold))
                                    .foregroundStyle(.white)
                                    .offset(x: 1.5)
                            }
                        }
                        .scaleEffect(isPlayHovering ? 1.08 : 1.0)
                    }
                    .buttonStyle(.plain)
                    .onHover { isHovered in
                        if isPlayHovering != isHovered {
                            withAnimation(.easeInOut(duration: 0.1)) { isPlayHovering = isHovered }
                        }
                    }
                    .padding(10)
                    .transition(.opacity)
                }
            }
            // 未悬停且未聚焦时使用 radius: 0 + .clear，彻底消除滚动期间 25+ 卡片的常驻离屏高斯模糊阴影
            .shadow(
                color: isFocused
                    ? themeManager.accentColor.opacity(0.4)
                    : (isHovering ? .black.opacity(0.18) : .clear),
                radius: isFocused ? 10 : (isHovering ? 6 : 0),
                y: isFocused ? 2 : (isHovering ? 3 : 0)
            )
            .scaleEffect((isHovering || isFocused) ? 1.02 : 1.0)
            .onHover { hovering in
                hoverDebounceTask?.cancel()
                hoverDebounceTask = nil
                if hovering {
                    guard !isHovering else { return }
                    let delayNs = hoverDelayMs * 1_000_000
                    hoverDebounceTask = Task { @MainActor in
                        try? await Task.sleep(nanoseconds: delayNs)
                        guard !Task.isCancelled else { return }
                        withAnimation(.easeInOut(duration: 0.15)) { isHovering = true }
                    }
                } else if isHovering {
                    withAnimation(.easeInOut(duration: 0.15)) { isHovering = false }
                }
            }
            .onDisappear {
                hoverDebounceTask?.cancel()
                hoverDebounceTask = nil
                if isHovering { isHovering = false }
            }

            Button {
                onSelect?()
            } label: {
                footer()
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            .buttonStyle(.plain)
        }
        .frame(width: fixedWidth)
    }
}

// MARK: - Unified Song Context Menu

struct SongContextMenuContent: View {
    let song: APISong
    var includeAddToPlaylist: Bool = true
    var addToQueueLabel: String = "添加到播放列表"
    var downloadLabel: String = "下载歌曲"
    var likeLabel: String = "喜欢这首歌"
    var includeDeleteDownload: Bool = true
    var destructiveActionTitle: String?
    var onDestructiveAction: (() -> Void)?

    @Environment(PlayerManager.self) private var player

    var body: some View {
        Button { player.play(song) } label: {
            Label("立即播放".localized, systemImage: "play.fill")
        }
        Button { player.playNext(song) } label: {
            Label("下一首播放".localized, systemImage: "text.insert")
        }
        Button { player.addToPlaylist(song) } label: {
            Label(addToQueueLabel.localized, systemImage: "text.badge.plus")
        }

        if includeAddToPlaylist {
            AddToPlaylistMenu(song: song)
        }

        if let destructiveTitle = destructiveActionTitle, let onDestructiveAction {
            Divider()
            Button(role: .destructive, action: onDestructiveAction) {
                Label(destructiveTitle.localized, systemImage: "trash")
            }
        }

        Divider()

        if DownloadManager.shared.downloadedSongIds.contains(song.id) {
            Button { DownloadManager.shared.revealInFinder(song.id) } label: {
                Label("在访达中显示".localized, systemImage: "folder")
            }
            if includeDeleteDownload {
                Button(role: .destructive) { DownloadManager.shared.deleteDownload(song.id) } label: {
                    Label("删除已下载文件".localized, systemImage: "trash")
                }
            }
        } else {
            Button { DownloadManager.shared.downloadSong(song) } label: {
                Label(downloadLabel.localized, systemImage: "arrow.down.circle")
            }
        }

        Divider()

        let liked = player.isLiked(song.id)
        Button { player.toggleLike(for: song) } label: {
            Label((liked ? "取消喜欢" : likeLabel).localized, systemImage: liked ? "heart.slash" : "heart")
        }
    }
}

// MARK: - Unified Detail Back Button, Table Header, State View, Search Field & Description

struct DetailBackButton: View {
    let onBack: () -> Void
    @Environment(ThemeManager.self) private var themeManager

    var body: some View {
        Button(action: onBack) {
            Image(systemName: "chevron.left")
                .font(.system(size: 14, weight: .bold))
                .foregroundStyle(themeManager.accentColor)
                .padding(8)
                .background(themeManager.tintColor, in: Circle())
        }
        .padding(.horizontal, 6)
        .buttonStyle(.plain)
        .keyboardShortcut("[", modifiers: [.command])
        .help("返回 (⌘[)".localized)
    }
}

struct SongTableHeader: View {
    var showArtist: Bool = true
    var showAlbum: Bool = true
    var artistWidth: CGFloat = 160
    var albumWidth: CGFloat = 160
    var horizontalPadding: CGFloat = 24

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 0) {
                Text("#").frame(width: 36, alignment: .center)
                Text("标题".localized).frame(maxWidth: .infinity, alignment: .leading)
                if showArtist {
                    Text("艺人".localized).frame(width: artistWidth, alignment: .leading)
                }
                if showAlbum {
                    Text("专辑".localized).frame(width: albumWidth, alignment: .leading)
                }
                Image(systemName: "clock").frame(width: 60, alignment: .trailing)
            }
            .font(.system(size: 11, weight: .medium))
            .foregroundStyle(.secondary)
            .padding(.horizontal, horizontalPadding)
            .padding(.bottom, 6)

            Divider()
                .padding(.horizontal, horizontalPadding)
                .opacity(0.4)
        }
    }
}

struct ContentStateView: View {
    let icon: String
    let title: String
    var subtitle: String?
    var iconSize: CGFloat = 36
    var minHeight: CGFloat = 200
    var actionTitle: String?
    var onAction: (() -> Void)?

    var body: some View {
        VStack(spacing: 12) {
            Image(systemName: icon)
                .font(.system(size: iconSize))
                .foregroundStyle(.tertiary)
            Text(title)
                .font(.headline)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
            if let subtitle {
                Text(subtitle)
                    .font(.subheadline)
                    .foregroundStyle(.tertiary)
                    .multilineTextAlignment(.center)
            }
            if let actionTitle, let onAction {
                Button(actionTitle, action: onAction)
                    .buttonStyle(.bordered)
            }
        }
        .frame(maxWidth: .infinity, minHeight: minHeight)
    }
}

struct InlineSearchField: View {
    let placeholder: String
    @Binding var text: String
    var width: CGFloat = 220

    var body: some View {
        HStack(spacing: 6) {
            Image(systemName: "magnifyingglass")
                .font(.system(size: 11))
                .foregroundStyle(.secondary)
            TextField(placeholder, text: $text)
                .textFieldStyle(.plain)
                .font(.system(size: 12))
            if !text.isEmpty {
                Button { text = "" } label: {
                    Image(systemName: "xmark.circle.fill")
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                }
                .buttonStyle(.plain)
            }
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 5)
        .frame(width: width)
        .background(Color.primary.opacity(0.05), in: RoundedRectangle(cornerRadius: 7))
        .overlay(RoundedRectangle(cornerRadius: 7).stroke(Color.primary.opacity(0.08), lineWidth: 0.5))
    }
}

struct ExpandableDescriptionView: View {
    let title: String
    let text: String
    @Environment(ThemeManager.self) private var themeManager
    @State private var isExpanded = false

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(title).font(.headline)
            Text(text)
                .font(.system(size: 13))
                .foregroundStyle(.secondary)
                .lineLimit(isExpanded ? nil : 4)
            Button((isExpanded ? "收起" : "更多").localized) {
                isExpanded.toggle()
            }
            .buttonStyle(.plain)
            .font(.system(size: 12))
            .foregroundStyle(themeManager.accentColor)
        }
    }
}

// MARK: - Unified Chrome Controls (Volume, Progress, Picker Header, Sidebar Pill)

struct VolumeControlView: View {
    @Environment(PlayerManager.self) private var player
    var trackHeight: CGFloat = 3
    var sliderWidth: CGFloat = 76
    var iconColor: Color = .secondary
    var activeColor: Color?
    var inactiveColor: Color?
    var sliderLeading: Bool = false

    @State private var lastVolume: Double = 0.5

    init(
        trackHeight: CGFloat = 3,
        sliderWidth: CGFloat = 76,
        iconColor: Color = .secondary,
        activeColor: Color? = nil,
        inactiveColor: Color? = nil,
        sliderLeading: Bool = false
    ) {
        self.trackHeight = trackHeight
        self.sliderWidth = sliderWidth
        self.iconColor = iconColor
        self.activeColor = activeColor
        self.inactiveColor = inactiveColor
        self.sliderLeading = sliderLeading
    }

    private var volumeIcon: String {
        if player.volume == 0   { return "speaker.slash.fill" }
        if player.volume < 0.33 { return "speaker.wave.1.fill" }
        if player.volume < 0.66 { return "speaker.wave.2.fill" }
        return "speaker.wave.3.fill"
    }

    var body: some View {
        @Bindable var boundPlayer = player
        let slider = ProgressSlider(
            value: $boundPlayer.volume,
            trackHeight: trackHeight,
            activeColor: activeColor,
            inactiveColor: inactiveColor
        )
        .frame(width: sliderWidth)

        let muteButton = Button {
            if player.volume > 0 {
                lastVolume = player.volume
                player.volume = 0
            } else {
                player.volume = lastVolume > 0 ? lastVolume : 0.5
            }
        } label: {
            Image(systemName: volumeIcon)
                .font(.system(size: 18))
                .foregroundStyle(iconColor)
                .contentTransition(.symbolEffect(.replace.byLayer))
                .animation(.smooth(duration: 0.2), value: volumeIcon)
                .frame(width: 22, alignment: .leading)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help(player.volume == 0 ? "取消静音".localized : "静音".localized)

        HStack(spacing: 8) {
            if sliderLeading {
                slider
                muteButton
            } else {
                muteButton
                slider
            }
        }
    }
}

struct PlaybackProgressView: View {
    @Environment(PlayerManager.self) private var player
    var trackHeight: CGFloat = 3
    var interactiveHeight: CGFloat = 10
    var activeColor: Color?
    var inactiveColor: Color?
    var showTimeLabels: Bool = true
    var labelFontSize: CGFloat = 10
    var labelColor: Color = .secondary
    var spacing: CGFloat = 4

    var body: some View {
        VStack(spacing: spacing) {
            PlaybackProgressSliderLeaf(
                trackHeight: trackHeight,
                interactiveHeight: interactiveHeight,
                activeColor: activeColor,
                inactiveColor: inactiveColor
            )
            if showTimeLabels {
                PlaybackTimeLabelsLeaf(fontSize: labelFontSize, color: labelColor)
            }
        }
    }
}

private struct PlaybackProgressSliderLeaf: View {
    @Environment(PlayerManager.self) private var player
    let trackHeight: CGFloat
    let interactiveHeight: CGFloat
    let activeColor: Color?
    let inactiveColor: Color?

    var body: some View {
        @Bindable var boundPlayer = player
        ProgressSlider(
            value: $boundPlayer.sliderProgress,
            trackHeight: trackHeight,
            activeColor: activeColor,
            inactiveColor: inactiveColor,
            interactiveHeight: interactiveHeight,
            commitsOnDragEnd: true,
            onCommit: { boundPlayer.seek(byProgress: $0) }
        )
    }
}

private struct PlaybackTimeLabelsLeaf: View {
    @Environment(PlayerManager.self) private var player
    let fontSize: CGFloat
    let color: Color

    var body: some View {
        HStack {
            Text(player.currentTimeText)
                .font(.system(size: fontSize).monospacedDigit())
                .foregroundStyle(color)
            Spacer()
            Text(player.remainingTimeText)
                .font(.system(size: fontSize).monospacedDigit())
                .foregroundStyle(color)
        }
    }
}

struct PopoverPickerHeader: View {
    let icon: String
    let title: String
    var trailingText: String?
    var subtitle: String?
    @Environment(ThemeManager.self) private var themeManager

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                Image(systemName: icon)
                    .foregroundStyle(themeManager.accentColor)
                    .font(.system(size: 15))
                Text(title).font(.headline)
                Spacer()
                if let trailingText {
                    Text(trailingText)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
            }
            if let subtitle {
                Text(subtitle)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Divider()
        }
    }
}

// MARK: - Window-bounded Popover

private var WindowBoundedPopoverKey: UInt8 = 0
private var WindowBoundedPopoverDelegateKey: UInt8 = 0

private final class WindowBoundedPopoverAnchorBox {
    weak var view: NSView?
}

private struct WindowBoundedPopoverAnchor: NSViewRepresentable {
    let box: WindowBoundedPopoverAnchorBox

    func makeNSView(context: Context) -> NSView {
        let view = NSView()
        box.view = view
        return view
    }

    func updateNSView(_ nsView: NSView, context: Context) {}
}

private final class WindowBoundedPopoverDelegate: NSObject, NSPopoverDelegate {
    private let onClose: () -> Void

    init(onClose: @escaping () -> Void) {
        self.onClose = onClose
    }

    func popoverDidShow(_ notification: Notification) {
        guard let popover = notification.object as? NSPopover else { return }
        clampToMainWindow(popover)
        DispatchQueue.main.async { self.clampToMainWindow(popover) }
    }

    func popoverDidClose(_ notification: Notification) {
        if let popover = notification.object as? NSPopover {
            WindowBoundedPopover.activePopovers.remove(popover)
        }
        onClose()
    }

    private func clampToMainWindow(_ popover: NSPopover) {
        guard let popoverWindow = popover.contentViewController?.view.window else { return }
        let candidates = NSApplication.shared.windows.filter {
            $0 !== popoverWindow && $0.contentView != nil
        }
        guard let appWindow = candidates.first(where: \.isMainWindow)
                ?? candidates.first(where: \.isKeyWindow)
                ?? candidates.max(by: { $0.frame.width * $0.frame.height < $1.frame.width * $1.frame.height }) else { return }

        let bounds = appWindow.frame.insetBy(dx: 4, dy: 4)
        var frame = popoverWindow.frame

        if frame.minX < bounds.minX {
            frame.origin.x = bounds.minX
        }
        if frame.maxX > bounds.maxX {
            frame.origin.x = bounds.maxX - frame.width
        }
        if frame.minY < bounds.minY {
            frame.origin.y = bounds.minY
        }
        if frame.maxY > bounds.maxY {
            frame.origin.y = bounds.maxY - frame.height
        }

        let currentOrigin = popoverWindow.frame.origin
        if currentOrigin != frame.origin {
            popoverWindow.setFrameOrigin(frame.origin)
        }
    }
}

private enum WindowBoundedPopover {
    static let activePopovers = NSHashTable<NSPopover>.weakObjects()

    static func present<Content: View>(
        _ content: Content,
        relativeTo anchor: NSView,
        width: CGFloat,
        onClose: @escaping () -> Void
    ) {
        activePopovers.allObjects.forEach { $0.performClose(nil) }
        close(anchor)

        let hostedContent = AnyView(
            content
                .environment(ThemeManager.shared)
                .environment(LanguageManager.shared)
                .frame(width: width)
        )
        let hostingController = NSHostingController(rootView: hostedContent)
        let popover = NSPopover()
        popover.behavior = .transient
        popover.contentViewController = hostingController

        let delegate = WindowBoundedPopoverDelegate(onClose: onClose)
        popover.delegate = delegate
        objc_setAssociatedObject(popover, &WindowBoundedPopoverDelegateKey, delegate, .OBJC_ASSOCIATION_RETAIN)
        objc_setAssociatedObject(anchor, &WindowBoundedPopoverKey, popover, .OBJC_ASSOCIATION_RETAIN)
        activePopovers.add(popover)

        popover.show(relativeTo: anchor.bounds, of: anchor, preferredEdge: .maxY)
    }

    static func close(_ anchor: NSView) {
        guard let popover = objc_getAssociatedObject(anchor, &WindowBoundedPopoverKey) as? NSPopover else { return }
        objc_setAssociatedObject(anchor, &WindowBoundedPopoverKey, nil, .OBJC_ASSOCIATION_RETAIN)
        popover.performClose(nil)
    }
}

struct SidebarFooterPillButton<Label: View, PopoverContent: View>: View {
    let helpText: String
    @Binding var isPresented: Bool
    @ViewBuilder let label: () -> Label
    @ViewBuilder let popoverContent: () -> PopoverContent
    var popoverWidth: CGFloat = 260
    @State private var isHovered = false
    @State private var anchorBox = WindowBoundedPopoverAnchorBox()

    init(
        helpText: String,
        isPresented: Binding<Bool>,
        popoverWidth: CGFloat = 260,
        @ViewBuilder label: @escaping () -> Label,
        @ViewBuilder popoverContent: @escaping () -> PopoverContent
    ) {
        self.helpText = helpText
        self._isPresented = isPresented
        self.popoverWidth = popoverWidth
        self.label = label
        self.popoverContent = popoverContent
    }

    var body: some View {
        Button {
            guard let anchor = anchorBox.view else { return }
            if isPresented {
                WindowBoundedPopover.close(anchor)
                isPresented = false
            } else {
                WindowBoundedPopover.present(
                    popoverContent(),
                    relativeTo: anchor,
                    width: popoverWidth
                ) {
                    isPresented = false
                }
                isPresented = true
            }
        } label: {
            label()
                .frame(maxWidth: .infinity)
                .frame(height: 26)
                .background(
                    RoundedRectangle(cornerRadius: 6)
                        .fill(isHovered ? Color.primary.opacity(0.08) : Color.primary.opacity(0.04))
                )
                .overlay(
                    RoundedRectangle(cornerRadius: 6)
                        .stroke(Color.primary.opacity(isHovered ? 0.12 : 0.04), lineWidth: 0.5)
                )
                .contentShape(Rectangle())
        }
        .background(WindowBoundedPopoverAnchor(box: anchorBox))
        .buttonStyle(.plain)
        .onHover { isHovered = $0 }
        .help(helpText)
    }
}
