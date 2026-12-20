//
//  QueueRowView.swift
//  OrcaMusic
//

import SwiftUI

// MARK: - Subview for Queue Row

struct QueueRowView: View {
    let song: APISong
    let index: Int
    var isDragging: Bool = false
    var isDropTarget: Bool = false
    var onDragStarted: (() -> Void)?
    var onDragEnded: (() -> Void)?
    var onDropTargetChanged: ((Bool) -> Void)?
    var onReorder: ((Int, Int) -> Void)?

    @Environment(PlayerManager.self) private var player
    @Environment(ThemeManager.self) private var themeManager
    @State private var isHovered = false

    var body: some View {
        let isCurrent = player.currentSong?.id == song.id

        HStack(spacing: 8) {
            // Drag Handle (悬停时清晰可见，便于鼠标拖动调整顺序)
            Image(systemName: "line.3.horizontal")
                .font(.system(size: 10, weight: .semibold))
                .foregroundStyle(isHovered ? themeManager.accentColor.opacity(0.85) : Color.secondary.opacity(0.2))
                .frame(width: 12)
                .help("拖拽调整待播顺序".localized)

            // Status / Play indicator
            ZStack {
                if isCurrent {
                    Image(systemName: player.isPlaying ? "speaker.wave.2.fill" : "pause.fill")
                        .font(.system(size: 11))
                        .foregroundStyle(themeManager.accentColor)
                } else if isHovered {
                    Image(systemName: "play.fill")
                        .font(.system(size: 10))
                        .foregroundStyle(.primary)
                } else {
                    Text("\(index + 1)")
                        .font(.system(size: 11).monospacedDigit())
                        .foregroundStyle(.secondary)
                }
            }
            .frame(width: 20)

            // Cover
            SongCoverThumbnailView(song: song, size: 32)
                .frame(width: 32, height: 32)
                .clipShape(RoundedRectangle(cornerRadius: 4))

            // Title & Artist
            VStack(alignment: .leading, spacing: 2) {
                Text(song.name)
                    .font(.system(size: 12, weight: isCurrent ? .semibold : .regular))
                    .foregroundStyle(isCurrent ? themeManager.accentColor : .primary)
                    .lineLimit(1)

                Text(song.displayArtist)
                    .font(.system(size: 10))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }

            Spacer()

            if isHovered {
                HStack(spacing: 4) {
                    DownloadButton(song: song, iconSize: 12)
                        .frame(width: 22, height: 22)

                    QueueRemoveButton(
                        action: { player.removeFromPlaylist(song: song) },
                        tooltip: "从待播移除".localized
                    )
                }
                .padding(.trailing, 2)
            } else {
                HStack(spacing: 6) {
                    if DownloadManager.shared.isDownloaded(song.id) {
                        Image(systemName: "arrow.down.circle.fill")
                            .font(.system(size: 10))
                            .foregroundStyle(themeManager.accentColor.opacity(0.8))
                    }
                    Text(song.durationText)
                        .font(.system(size: 10).monospacedDigit())
                        .foregroundStyle(.secondary)
                }
            }
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 5)
        .background(
            RoundedRectangle(cornerRadius: 6)
                .fill(
                    isDropTarget
                        ? themeManager.accentColor.opacity(0.18)
                        : (isHovered
                            ? Color.primary.opacity(0.06)
                            : (isCurrent ? themeManager.tintColor : Color.clear))
                )
        )
        .overlay(
            RoundedRectangle(cornerRadius: 6)
                .stroke(isDropTarget ? themeManager.accentColor : Color.clear, lineWidth: 1.2)
        )
        .opacity(isDragging ? 0.45 : 1.0)
        .contentShape(Rectangle())
        .onHover { hovering in
            if isHovered != hovering {
                isHovered = hovering
            }
        }
        .onTapGesture {
            player.play(song)
        }
        .draggable("\(song.id)") {
            HStack(spacing: 8) {
                Image(systemName: "music.note")
                    .font(.system(size: 12))
                Text(song.name)
                    .font(.system(size: 12, weight: .medium))
                    .lineLimit(1)
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 6)
            .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 6))
            .onAppear {
                onDragStarted?()
            }
        }
        .dropDestination(for: String.self) { items, _ in
            onDragEnded?()
            guard let firstStr = items.first, let fromId = Int(firstStr) else { return false }
            onReorder?(fromId, song.id)
            return true
        } isTargeted: { targeted in
            onDropTargetChanged?(targeted)
            if !targeted {
                onDragEnded?()
            }
        }
        .contextMenu {
            Button {
                player.play(song)
            } label: {
                Label("立即播放".localized, systemImage: "play.fill")
            }

            Button {
                player.playNext(song)
            } label: {
                Label("下一首播放".localized, systemImage: "text.line.first.and.arrowtriangle.forward")
            }

            // MARK: - 添加到自建歌单
            AddToPlaylistMenu(song: song)

            Divider()

            Button {
                player.moveSongToTop(song)
            } label: {
                Label("移至顶部".localized, systemImage: "arrow.up.to.line")
            }

            Button {
                player.moveSongToBottom(song)
            } label: {
                Label("移至底部".localized, systemImage: "arrow.down.to.line")
            }

            Divider()

            Button(role: .destructive) {
                player.removeFromPlaylist(song: song)
            } label: {
                Label("从清单移除".localized, systemImage: "trash")
            }
        }
    }
}

// MARK: - Queue Remove Button (专属大热区悬停高亮按钮)

struct QueueRemoveButton: View {
    let action: () -> Void
    var tooltip: String = "从待播移除".localized
    @State private var isHovered = false

    var body: some View {
        Button {
            action()
        } label: {
            ZStack {
                Circle()
                    .fill(isHovered ? Color.primary.opacity(0.12) : Color.clear)
                    .frame(width: 22, height: 22)

                Image(systemName: "xmark")
                    .font(.system(size: 10, weight: .bold))
                    .foregroundStyle(isHovered ? .primary : .secondary)
            }
            .frame(width: 24, height: 24)
            .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .onHover { isHovering in
            withAnimation(.easeInOut(duration: 0.12)) {
                isHovered = isHovering
            }
        }
        .help(tooltip)
    }
}

#Preview {
    QueueView()
        .environment(PlayerManager())
        .environment(ThemeManager.shared)
        .environment(LanguageManager.shared)
}
