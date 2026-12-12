//
//  QueueView.swift
//  glMusic
//
//  Created by go love on 10/26/26.
//

import SwiftUI

enum QueueTab: Int, CaseIterable, Identifiable {
    case queue
    case history

    var id: Int { rawValue }

    var title: String {
        switch self {
        case .queue: return "待播清单".localized
        case .history: return "播放历史".localized
        }
    }
}

struct QueueView: View {
    @Binding var selection: String?
    @Environment(PlayerManager.self) private var player
    @Environment(ThemeManager.self) private var themeManager
    @Environment(LanguageManager.self) private var languageManager

    @State private var selectedTab: QueueTab = .queue
    @State private var historyManager = HistoryManager.shared
    @State private var draggingSongId: Int?
    @State private var dropTargetSongId: Int?

    init(selection: Binding<String?>? = nil) {
        self._selection = selection ?? .constant(nil)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            // MARK: - Header
            HStack(alignment: .center, spacing: 10) {
                // 分段选择器
                Picker("", selection: $selectedTab) {
                    Text(String(format: "%@ (%d)", "待播".localized, player.playlist.count))
                        .tag(QueueTab.queue)
                    Text(String(format: "%@ (%d)", "历史".localized, historyManager.historyItems.count))
                        .tag(QueueTab.history)
                }
                .pickerStyle(.segmented)
                .frame(width: 175)

                Spacer()

                if selectedTab == .queue {
                    // 心动模式 / 自动无限漫游开关 (Apple Music 风格)
                    Button {
                        withAnimation(.spring(response: 0.3, dampingFraction: 0.7)) {
                            player.toggleInfiniteRoaming()
                        }
                    } label: {
                        HStack(spacing: 4) {
                            HeartbeatModeIcon(isActive: player.isInfiniteRoamingEnabled, size: 12)
                            Text("心动模式".localized)
                                .font(.system(size: 11, weight: .medium))
                        }
                        .foregroundStyle(player.isInfiniteRoamingEnabled ? themeManager.accentColor : .secondary)
                        .padding(.horizontal, 7)
                        .padding(.vertical, 3)
                        .background(
                            player.isInfiniteRoamingEnabled
                                ? themeManager.accentColor.opacity(0.15)
                                : Color.white.opacity(0.06),
                            in: Capsule()
                        )
                    }
                    .buttonStyle(.plain)
                    .help(
                        player.isInfiniteRoamingEnabled
                            ? "心动模式 / 无限漫游已开启 (播完自动接续相似歌曲)".localized
                            : "开启心动模式 / 相似歌曲无限漫游".localized
                    )

                    // 清空操作
                    if !player.playlist.isEmpty {
                        Button("清空".localized) {
                            player.clearPlaylist()
                        }
                        .buttonStyle(.plain)
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(themeManager.accentColor)
                    }
                } else if selectedTab == .history && !historyManager.historyItems.isEmpty {
                    Button("清空".localized) {
                        historyManager.clearAll()
                    }
                    .buttonStyle(.plain)
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(themeManager.accentColor)
                }

                // 关闭按钮
                Button {
                    player.isShowingQueue = false
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .font(.system(size: 15))
                        .foregroundStyle(.secondary)
                }
                .buttonStyle(.plain)
                .padding(.leading, 4)
            }
            .padding(.horizontal, 14)
            .padding(.top, 12)
            .padding(.bottom, 10)

            Divider()

            // MARK: - List Content
            if selectedTab == .queue {
                queueContent
            } else {
                historyContent
            }
        }
        .frame(width: 330, height: 460)
        .background(.regularMaterial)
    }

    // MARK: - Queue Tab Content

    @ViewBuilder
    private var queueContent: some View {
        if player.playlist.isEmpty {
            VStack(spacing: 8) {
                Spacer()
                Image(systemName: "music.note.list")
                    .font(.system(size: 32))
                    .foregroundStyle(.tertiary)
                Text("清单为空".localized)
                    .font(.system(size: 13))
                    .foregroundStyle(.secondary)
                Spacer()
            }
            .frame(maxWidth: .infinity)
        } else {
            ScrollView {
                LazyVStack(spacing: 2) {
                    ForEach(player.playlist.indexed()) { item in
                        QueueRowView(
                            song: item.element,
                            index: item.index,
                            isDragging: draggingSongId == item.element.id,
                            isDropTarget: dropTargetSongId == item.element.id && draggingSongId != item.element.id,
                            onDragStarted: { draggingSongId = item.element.id },
                            onDragEnded: {
                                draggingSongId = nil
                                dropTargetSongId = nil
                            },
                            onDropTargetChanged: { targeted in
                                dropTargetSongId = targeted ? item.element.id : nil
                            },
                            onReorder: { fromId, toId in
                                guard let fromIdx = player.playlist.firstIndex(where: { $0.id == fromId }),
                                      let toIdx = player.playlist.firstIndex(where: { $0.id == toId }) else { return }
                                withAnimation(.easeInOut(duration: 0.22)) {
                                    player.movePlaylistSong(fromIndex: fromIdx, toIndex: toIdx)
                                }
                            }
                        )
                    }
                }
                .padding(.horizontal, 8)
                .padding(.vertical, 6)
            }
        }
    }

    // MARK: - History Tab Content

    @ViewBuilder
    private var historyContent: some View {
        if historyManager.historyItems.isEmpty {
            VStack(spacing: 8) {
                Spacer()
                Image(systemName: "clock.arrow.circlepath")
                    .font(.system(size: 32))
                    .foregroundStyle(.tertiary)
                Text("暂无播放历史".localized)
                    .font(.system(size: 13))
                    .foregroundStyle(.secondary)
                Spacer()
            }
            .frame(maxWidth: .infinity)
        } else {
            VStack(spacing: 0) {
                ScrollView {
                    LazyVStack(spacing: 2) {
                        ForEach(historyManager.historyItems) { item in
                            QueueHistoryRowView(
                                item: item,
                                onRemove: {
                                    historyManager.remove(item: item)
                                }
                            )
                        }
                    }
                    .padding(.horizontal, 8)
                    .padding(.vertical, 6)
                }

                Divider()

                // 底部通往完整历史页面的按钮
                Button {
                    player.isShowingQueue = false
                    selection = "history"
                } label: {
                    HStack(spacing: 4) {
                        Text("查看全部历史与统计".localized)
                            .font(.system(size: 11, weight: .medium))
                        Image(systemName: "chevron.right")
                            .font(.system(size: 9, weight: .semibold))
                    }
                    .foregroundStyle(themeManager.accentColor)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 8)
                    .background(Color.primary.opacity(0.02))
                }
                .buttonStyle(.plain)
            }
        }
    }
}
