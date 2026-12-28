//
//  HistoryView.swift
//  OrcaMusic
//
//  Created by go love on 11/8/26.
//

import SwiftUI

struct HistoryView: View {
    @Binding var selection: String?
    @Environment(PlayerManager.self) private var player
    @Environment(ThemeManager.self) private var themeManager

    @State private var historyManager = HistoryManager.shared
    @State private var searchText = ""
    @State private var showClearConfirm = false
    @State private var tableWidth: CGFloat = 0

    init(selection: Binding<String?>? = nil) {
        self._selection = selection ?? .constant("history")
    }

    private func computeFilteredItems() -> [PlayHistoryItem] {
        let trimmed = searchText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return historyManager.historyItems }
        let query = trimmed.lowercased()
        return historyManager.historyItems.filter { item in
            item.song.name.lowercased().contains(query) ||
            item.song.displayArtist.lowercased().contains(query) ||
            item.song.displayAlbum.lowercased().contains(query)
        }
    }

    private var tableHeader: some View {
        VStack(spacing: 0) {
            GeometryReader { geo in
                let cols = SongTableLayout.columns(totalWidth: geo.size.width, horizontalPadding: 28, trailingWidth: 250)
                HStack(spacing: 0) {
                    Text("#").frame(width: 36, alignment: .center)
                    Text("歌曲".localized).frame(width: cols.title - 10, alignment: .leading).padding(.leading, 10)
                    Text("歌手".localized).frame(width: cols.artist, alignment: .leading)
                    Text("专辑".localized).frame(width: cols.album, alignment: .leading)
                    Text("喜欢".localized).frame(width: SongTableLayout.likeWidth, alignment: .leading)
                    Text("播放时间".localized).frame(width: 120, alignment: .leading)
                    Text("时长".localized).frame(width: 60, alignment: .trailing)
                }
                .padding(.horizontal, 28)
            }
            .frame(height: 16)
            .font(.system(size: 11, weight: .medium))
            .foregroundStyle(.secondary)
            .padding(.top, 6)
            .padding(.bottom, 6)
        }
    }

    var body: some View {
        // 单次计算过滤结果与歌曲数组，彻底消除 ForEach 内每行 O(M²) 重复过滤与数组拷贝
        let items = computeFilteredItems()
        let songs = items.map(\.song)

        ScrollView {
            if historyManager.historyItems.isEmpty {
                ContentStateView(
                    icon: "clock.arrow.circlepath",
                    title: "暂无播放历史".localized,
                    subtitle: "开始听歌后，播放过的歌曲将自动记录在这里".localized,
                    iconSize: 38,
                    minHeight: 280
                )
                .padding(.top, 40)
            } else if items.isEmpty {
                ContentStateView(
                    icon: "magnifyingglass",
                    title: String(format: "未找到与“%@”相关的播放记录".localized, searchText),
                    iconSize: 36,
                    minHeight: 240,
                    actionTitle: "清除搜索".localized
                ) {
                    searchText = ""
                }
                .padding(.top, 40)
            } else {
                LazyVStack(spacing: 0) {
                    ForEach(items.indexed()) { row in
                        HistoryRowView(
                            item: row.element,
                            index: row.index + 1,
                            onPlay: { player.playAll(songs, from: row.index) },
                            onRemove: {
                                withAnimation(.easeInOut(duration: 0.2)) {
                                    historyManager.remove(item: row.element)
                                }
                            }
                        )
                    }
                }
                .measureTableWidth($tableWidth)
                .padding(.bottom, 120)
            }
        }
        .safeAreaInset(edge: .top, spacing: 0) {
            VStack(alignment: .leading, spacing: 0) {
                HStack(alignment: .bottom) {
                    VStack(alignment: .leading, spacing: 4) {
                        Text("播放历史".localized)
                            .font(.system(size: 30, weight: .bold))

                        if !historyManager.historyItems.isEmpty {
                            Text(String(
                                format: "%d 首歌曲 · %@".localized,
                                historyManager.historyItems.count,
                                "记录您最近播放过的音乐".localized
                            ))
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                        }
                    }

                    Spacer()

                    if !historyManager.historyItems.isEmpty {
                        HStack(spacing: 12) {
                            InlineSearchField(placeholder: "搜索播放历史...".localized, text: $searchText, width: 200)

                            Button { showClearConfirm = true } label: {
                                HStack(spacing: 5) {
                                    Image(systemName: "trash").font(.system(size: 11))
                                    Text("清空历史".localized).font(.system(size: 12, weight: .medium))
                                }
                                .foregroundStyle(.secondary)
                                .padding(.horizontal, 10)
                                .padding(.vertical, 6)
                                .background(Color.primary.opacity(0.04), in: RoundedRectangle(cornerRadius: 6))
                            }
                            .buttonStyle(.plain)
                            .help("清空历史".localized)
                        }
                    }
                }
                .padding(.horizontal, 28)
                .padding(.top, 16)
                .padding(.bottom, 12)

                if !items.isEmpty {
                    PlaybackActionBar(songs: songs, showDownloadAll: false)
                        .padding(.horizontal, 28)
                        .padding(.bottom, 12)

                    tableHeader
                        .tableHeaderFrame(measuredWidth: tableWidth, height: 28)

                }
            }
            .background(StickyHeaderBackground())
        }
        .alert("清空播放历史".localized, isPresented: $showClearConfirm) {
            Button("取消".localized, role: .cancel) {}
            Button("清空".localized, role: .destructive) {
                withAnimation(.easeInOut(duration: 0.2)) {
                    historyManager.clearAll()
                }
            }
        } message: {
            Text("确定要清空所有的播放记录吗？清空后不可恢复。".localized)
        }
    }
}
