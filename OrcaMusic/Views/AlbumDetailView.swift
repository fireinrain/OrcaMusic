//
//  AlbumDetailView.swift
//  OrcaMusic
//
//  Created by go love on 10/26/26.
//

import SwiftUI
import os

struct AlbumDetailView: View {
    let albumId: Int
    var onBack: (() -> Void)?
    @Environment(ThemeManager.self) private var themeManager

    @State private var album: APIAlbumDetail?
    @State private var songs: [APISong] = []
    @State private var isLoading = true
    @State private var tableWidth: CGFloat = 0

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                if isLoading {
                    ProgressView("加载专辑中...".localized)
                        .frame(maxWidth: .infinity, minHeight: 200)
                } else if songs.isEmpty {
                    ContentStateView(icon: "music.note", title: "暂无歌曲数据".localized)
                } else {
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
                    .measureTableWidth($tableWidth)

                    if let desc = album?.description, !desc.isEmpty {
                        ExpandableDescriptionView(title: "专辑介绍".localized, text: desc.localized)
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
        }
        .safeAreaInset(edge: .top, spacing: 0) {
            VStack(spacing: 0) {
                HStack(alignment: .top) {
                    if let onBack {
                        DetailBackButton(onBack: onBack)
                    }
                    headerSection
                        .padding(.leading, onBack == nil ? 24 : 0)
                    Spacer()
                }
                if !songs.isEmpty {
                    SongTableHeader(showAlbum: false)
                        .tableHeaderFrame(measuredWidth: tableWidth)
                }
            }
            .background(StickyHeaderBackground())
            .zIndex(3)
        }
        .padding(.top, 6)
        .task { await loadAlbum() }
    }

    private var headerSection: some View {
        HStack(alignment: .top, spacing: 24) {
            CachedAsyncCoverView(
                urlString: album?.coverUrl ?? album?.picUrl,
                placeholderIcon: "square.stack",
                targetSize: 180,
                cornerRadius: 12,
                cancelOnDisappear: true
            )
            .frame(width: 180, height: 180)
            .shadow(color: .black.opacity(0.12), radius: 8, y: 4)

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
