//
//  AlbumDetailView.swift
//  glMusic
//
//  Created by go love on 10/26/26.
//

import SwiftUI
import os

struct AlbumDetailView: View {
    let albumId: Int
    var onBack: (() -> Void)?
    @Environment(PlayerManager.self) private var player
    @Environment(ThemeManager.self) private var themeManager

    @State private var album: APIAlbumDetail?
    @State private var songs: [APISong] = []
    @State private var isLoading = true
    @State private var isShowingFullDesc = false

    var body: some View {
        ZStack(alignment: .top){



            ScrollView {
                VStack(alignment: .leading, spacing: 0) {


                if isLoading {
                    ProgressView("加载专辑中...".localized)
                        .frame(maxWidth: .infinity, minHeight: 200)
                } else if songs.isEmpty {
                    VStack(spacing: 12) {
                        Image(systemName: "music.note")
                            .font(.system(size: 36))
                            .foregroundStyle(.tertiary)
                        Text("暂无歌曲数据".localized)
                            .font(.headline)
                            .foregroundStyle(.secondary)
                    }
                    .frame(maxWidth: .infinity, minHeight: 200)
                } else {




                    // Tracklist
                    LazyVStack(spacing: 0) {
                        ForEach(songs.indexed()) { item in
                            UnifiedSongRow(
                                song: item.element,
                                index: item.index + 1,
                                allSongs: songs,
                                showCover: false,
                                showAlbum: false,
                                artistWidth: 160
                            )
                        }
                    }

                    // Album Description & Release info
                    if let desc = album?.description, !desc.isEmpty {
                        VStack(alignment: .leading, spacing: 8) {
                            Text("专辑介绍".localized)
                                .font(.headline)

                            Text(desc.localized)
                                .font(.system(size: 13))
                                .foregroundStyle(.secondary)
                                .lineLimit(isShowingFullDesc ? nil : 4)

                            Button((isShowingFullDesc ? "收起" : "更多").localized) {
                                isShowingFullDesc.toggle()
                            }
                            .buttonStyle(.plain)
                            .font(.system(size: 12))
                            .foregroundStyle(themeManager.accentColor)
                        }
                        .padding(.horizontal, 24)
                        .padding(.top, 24)
                    }

                    if let pubDate = album?.publishDateText, !pubDate.isEmpty {
                        Text("发行于 %@".localized(with: pubDate))
                            .font(.caption)
                            .foregroundStyle(.tertiary)
                            .padding(.horizontal, 24)
                            .padding(.top, 16)
                    }

                    Spacer(minLength: 80)
                }
            }
//                .padding(.vertical,240)
        }
            .safeAreaInset(edge: .top, spacing: 0) {
                // 顶部常驻固定导航栏 (不随下方列表滚动)
                albumHeader

            }

        .task { await loadAlbum() }
    }
        .padding(.top,6)
}

    // MARK: - Top Pinned Bar

    private func topPinnedBar(onBack: @escaping () -> Void) -> some View {

            Button(action: onBack) {
                HStack(spacing: 5) {
                    Image(systemName: "chevron.left")
                        .font(.system(size: 14, weight: .bold))

                }
                .padding(8)
                .foregroundStyle(themeManager.accentColor)
                .background(themeManager.tintColor, in: Circle())

            }
            .padding(.horizontal , 6)
            .buttonStyle(.plain)
            .keyboardShortcut("[", modifiers: [.command])
            .help("返回 (⌘[)".localized)





    }

    // MARK: - Header Section

    private var headerSection: some View {
        HStack(alignment: .top, spacing: 24) {
            // Album Art (180x180 pt, Retina 360x360 px 下采样与后台硬解)
            CachedAsyncCoverView(
                urlString: album?.coverUrl ?? album?.picUrl,
                placeholderIcon: "square.stack",
                targetSize: 180,
                cornerRadius: 12,
                cancelOnDisappear: true
            )
            .frame(width: 180, height: 180)
            .shadow(color: .black.opacity(0.12), radius: 8, y: 4)

            // Info
            VStack(alignment: .leading, spacing: 6) {
                Text("专辑".localized)
                    .font(.caption.bold())
                    .foregroundStyle(.secondary)
                    .textCase(.uppercase)

                Text(album?.name ?? "专辑".localized)
                    .font(.system(size: 26, weight: .bold))
                    .lineLimit(2)

                if let artistName = album?.artist?.name {
                    Text(artistName)
                        .font(.system(size: 15, weight: .medium))
                        .foregroundStyle(themeManager.accentColor)
                }

                HStack(spacing: 6) {
                    if let year = album?.publishYear, !year.isEmpty {
                        Text(year)
                    }
                    if let size = album?.size, size > 0 {
                        Text("· %d 首歌曲".localized(with: size))
                    }
                    if let company = album?.company, !company.isEmpty {
                        Text(String(format: "· %@".localized, company))
                    }
                }
                .font(.system(size: 12))
                .foregroundStyle(.secondary)

                Spacer()

                // Actions (Play all & Shuffle & Download)
                PlaybackActionBar(
                    songs: songs,
                    playTitle: "播放全部".localized,
                    downloadTitle: "下载专辑".localized,
                    downloadHelpText: "下载此专辑全部歌曲到本地".localized
                )

                .padding(.bottom, 20)

            }

        }
        .frame(height: 190)
    }

    private var albumHeader:some View{
        VStack{
            if let onBack = onBack {
              VStack{
                    HStack(alignment: .top){
                        topPinnedBar(onBack: onBack)

                        // Header
                        headerSection
                            .padding(.top,12)
                        Spacer()
                    }
                    // Column headers
                    HStack(spacing: 0) {
                        Text("#").frame(width: 36, alignment: .center)
                        Text("标题".localized).frame(maxWidth: .infinity, alignment: .leading)
                        Text("艺人".localized).frame(width: 160, alignment: .leading)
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
                .zIndex(3)
                .background(.ultraThinMaterial)

            }

        }

    }

    private func loadAlbum() async {
        isLoading = true
        do {
            let res = try await NetworkManager.shared.albumDetail(id: albumId)
            album = res.album
            songs = res.songs ?? []
        } catch {
            AppLogger.ui.error("加载专辑失败: \(error.localizedDescription, privacy: .public)")
        }
        isLoading = false
    }
}

#Preview {
    AlbumDetailView(albumId: 32311)
        .environment(PlayerManager())
        .environment(ThemeManager.shared)
        .environment(LanguageManager.shared)
}
