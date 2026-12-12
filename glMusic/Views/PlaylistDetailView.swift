//
//  PlaylistDetailView.swift
//  glMusic
//
//  Created by go love on 10/24/26.
//

import SwiftUI
import os

struct PlaylistDetailView: View {
    let playlistId: Int
    var onBack: (() -> Void)?
    @Environment(PlayerManager.self) private var player
    @Environment(ThemeManager.self) private var themeManager

    @State private var playlist: APIPlaylist?
    @State private var songs: [APISong] = []
    @State private var isLoading = true
    @State private var hoveredSong: Int?



    var body: some View {
        ZStack(alignment: .top) {


            ScrollView {
                if isLoading {
                    ProgressView("加载中...".localized)
                        .frame(maxWidth: .infinity, minHeight: 200)
                } else if songs.isEmpty {
                    VStack(spacing: 12) {
                        Image(systemName: "music.note")
                            .font(.system(size: 36))
                            .foregroundStyle(.tertiary)
                        Text("歌单暂无歌曲".localized)
                            .font(.headline)
                            .foregroundStyle(.secondary)
                    }
                    .frame(maxWidth: .infinity, minHeight: 200)
                } else {
                    // Direct LazyVStack for optimal SwiftUI viewport virtualization
                    LazyVStack(spacing: 0) {
                        ForEach(songs.indexed()) { item in
                            UnifiedSongRow(song: item.element, index: item.index + 1, allSongs: songs)
                        }
                    }
                    .padding(.bottom, 80)
                }
            }
            .safeAreaInset(edge: .top, spacing: 0) {
                // 顶部常驻固定导航栏 (不随下方列表滚动)
                if let onBack = onBack {

                        VStack{
                            HStack(alignment: .top){
                                topPinnedBar(onBack: onBack)

                                // MARK: - Header

                                    headerSection
                                    .padding(.top, 12)
                                    .padding(.trailing, 24)

                            }
                            // Column headers
                            HStack(spacing: 0) {
                                Text("#").frame(width: 36, alignment: .center)
                                Text("标题".localized).frame(maxWidth: .infinity, alignment: .leading)
                                Text("艺人".localized).frame(width: 160, alignment: .leading)
                                Text("专辑".localized).frame(width: 160, alignment: .leading)
                                Image(systemName: "clock").frame(width: 60, alignment: .trailing)
                            }
                            .font(.system(size: 11, weight: .medium))
                            .foregroundStyle(.secondary)
                            .padding(.horizontal, 24)
                            .padding(.bottom, 6)
                            Divider()
                                .padding(.horizontal, 24)
                                .opacity(0.4)
                        }

                        .background(.ultraThinMaterial)
                        .zIndex(1)


                }
            }
        .task { await loadPlaylist() }
    }
        .padding(.top,6)
}

    // MARK: - Top Pinned Bar

    private func topPinnedBar(onBack: @escaping () -> Void) -> some View {

            Button(action: onBack) {

                    Image(systemName: "chevron.left")
                        .font(.system(size: 14, weight: .bold))

                .foregroundStyle(themeManager.accentColor)
                .padding(8)
                .background(themeManager.tintColor, in: Circle())

            }
            .padding(.horizontal , 6)
            .buttonStyle(.plain)
            .keyboardShortcut("[", modifiers: [.command])
            .help("返回 (⌘[)".localized)




    }

    // MARK: - Header

    private var headerSection: some View {
        HStack(alignment: .top){
            // Cover
            CachedAsyncCoverView(
                urlString: playlist?.displayCover,
                placeholderIcon: "music.note.list",
                targetSize: 180,
                cornerRadius: 12
            )
            .frame(width: 180, height: 180)
            .shadow(color: .black.opacity(0.15), radius: 6, y: 3)

            // Info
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

                // Play all + count
                PlaybackActionBar(songs: songs, downloadHelpText: "下载此歌单中的全部歌曲到本地".localized)
                    .padding(.bottom, 20)
            }
            .padding(.top, 8)
            .frame(height: 200)
        }
    }

    // MARK: - Load Data

    private func loadPlaylist() async {
        isLoading = true
        do {
            // 并发加载歌单信息和歌曲列表
            async let detailTask = NetworkManager.shared.playlistDetail(id: playlistId)
            async let songsTask = NetworkManager.shared.playlistTracks(id: playlistId, limit: 200)
            let (detail, fetchedSongs) = try await (detailTask, songsTask)
            playlist = detail
            songs = fetchedSongs
        } catch {
            AppLogger.ui.error("PlaylistDetail 加载失败: \(error.localizedDescription, privacy: .public)")
        }
        isLoading = false
    }
}

#Preview {
    PlaylistDetailView(playlistId: 1)
        .environment(PlayerManager())
        .environment(ThemeManager.shared)
        .environment(LanguageManager.shared)
        .frame(height: 800)
}
