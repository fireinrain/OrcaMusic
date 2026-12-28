//
//  PlaylistDetailView.swift
//  OrcaMusic
//
//  Created by go love on 10/24/26.
//

import SwiftUI
import os

struct PlaylistDetailView: View {
    let playlistId: Int
    var onBack: (() -> Void)?

    @State private var playlist: APIPlaylist?
    @State private var songs: [APISong] = []
    @State private var isLoading = true
    @State private var tableWidth: CGFloat = 0

    var body: some View {
        ScrollView {
            if isLoading {
                ProgressView("加载中...".localized)
                    .frame(maxWidth: .infinity, minHeight: 200)
            } else if songs.isEmpty {
                ContentStateView(icon: "music.note", title: "歌单暂无歌曲".localized)
            } else {
                LazyVStack(spacing: 0) {
                    ForEach(songs.indexed()) { item in
                        UnifiedSongRow(song: item.element, index: item.index + 1, allSongs: songs)
                    }
                }
                .measureTableWidth($tableWidth)
                .padding(.bottom, 80)
            }
        }
        .safeAreaInset(edge: .top, spacing: 0) {
            VStack(spacing: 0) {
                HStack(alignment: .top) {
                    if let onBack {
                        DetailBackButton(onBack: onBack)
                    }
                    headerSection
                        .padding(.leading, onBack == nil ? 24 : 0)
                        .padding(.trailing, 24)
                }
                if !songs.isEmpty {
                    SongTableHeader()
                        .tableHeaderFrame(measuredWidth: tableWidth)
                }
            }
            .background(StickyHeaderBackground())
            .zIndex(1)
        }
        .padding(.top, 6)
        .task { await loadPlaylist() }
    }

    private var headerSection: some View {
        HStack(alignment: .top) {
            CachedAsyncCoverView(
                urlString: playlist?.displayCover,
                placeholderIcon: "music.note.list",
                targetSize: 180,
                cornerRadius: 12
            )
            .frame(width: 180, height: 180)
            .shadow(color: .black.opacity(0.15), radius: 6, y: 3)

            VStack(alignment: .leading, spacing: 8) {
                Text("歌单".localized)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .textCase(.uppercase)

                Text(playlist?.name ?? "歌单".localized)
                    .font(.title.bold())
                    .lineLimit(2)

                if let desc = playlist?.description, !desc.isEmpty {
                    Text(desc)
                        .font(.system(size: 13))
                        .foregroundStyle(.secondary)
                        .lineLimit(3)
                }

                if let count = playlist?.trackCount {
                    Text(String(format: "%d 首歌曲".localized, count))
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }

                Spacer()

                PlaybackActionBar(songs: songs, downloadHelpText: "下载此歌单中的全部歌曲到本地".localized)
                    .padding(.bottom, 20)
            }
            .padding(.top, 8)
            .frame(height: 200)
        }
    }

    private func loadPlaylist() async {
        isLoading = true
        do {
            let pageSize = 200
            async let detailTask = NetworkManager.shared.playlistDetail(id: playlistId)
            async let firstBatchTask = NetworkManager.shared.playlistTracks(id: playlistId, limit: pageSize, offset: 0)
            let (detail, firstBatch) = try await (detailTask, firstBatchTask)
            playlist = detail
            songs = firstBatch
            isLoading = false

            // 若歌单超过 200 首，自动分页拉取剩余全部歌曲
            let expectedTotal = detail?.trackCount ?? Int.max
            var offset = firstBatch.count
            var lastCount = firstBatch.count
            var seenIds = Set(firstBatch.map(\.id))

            while lastCount >= pageSize && offset < expectedTotal {
                guard !Task.isCancelled else { return }
                let nextBatch = try await NetworkManager.shared.playlistTracks(
                    id: playlistId,
                    limit: pageSize,
                    offset: offset
                )
                lastCount = nextBatch.count
                guard !nextBatch.isEmpty else { break }
                let uniqueNew = nextBatch.filter { seenIds.insert($0.id).inserted }
                if !uniqueNew.isEmpty {
                    songs.append(contentsOf: uniqueNew)
                }
                offset += nextBatch.count
            }
        } catch {
            AppLogger.ui.error("PlaylistDetail 加载失败: \(error.localizedDescription, privacy: .public)")
            isLoading = false
        }
    }
}

#Preview {
    PlaylistDetailView(playlistId: 1)
        .environment(PlayerManager())
        .environment(ThemeManager.shared)
        .environment(LanguageManager.shared)
        .frame(height: 800)
}
