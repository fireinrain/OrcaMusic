//
//  ArtistDetailView.swift
//  OrcaMusic
//
//  Created by go love on 10/26/26.
//

import SwiftUI
import os

struct ArtistDetailView: View {
    let artistId: Int
    @Binding var selection: String?
    var onBack: (() -> Void)?
    @Environment(PlayerManager.self) private var player
    @Environment(ThemeManager.self) private var themeManager

    @State private var artist: APIArtistDetail?
    @State private var hotSongs: [APISong] = []
    @State private var albums: [APIAlbumDetail] = []
    @State private var isLoading = true
    @State private var columnWidth: CGFloat = 0
    var isPreview: Bool = false

    private let albumColumns = [GridItem(.adaptive(minimum: 150, maximum: 180), spacing: 20)]

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 24) {
                if isLoading {
                    ProgressView("加载艺人资料...".localized)
                        .frame(maxWidth: .infinity, minHeight: 200)
                } else {
                    if !hotSongs.isEmpty {
                        // 两列：左列前一半，右列后一半，按名次竖着读
                        let songs = Array(hotSongs.prefix(30))
                        let half = (songs.count + 1) / 2
                        HStack(alignment: .top, spacing: 0) {
                            songColumn(Array(songs.prefix(half)), startIndex: 0)
                            Rectangle()
                                .fill(Color.primary.opacity(0.08))
                                .frame(width: 1)
                                .padding(.vertical, 4)
                            songColumn(Array(songs.dropFirst(half)), startIndex: half)
                        }
                        .padding(.horizontal, 12)
                    }

                    if !albums.isEmpty {
                        VStack(alignment: .leading, spacing: 14) {
                            Text("专辑".localized)
                                .font(.title2.bold())
                                .padding(.horizontal, 24)

                            LazyVGrid(columns: albumColumns, spacing: 20) {
                                ForEach(albums) { alb in
                                    AlbumGridCard(album: alb, onSelect: {
                                        selection = "album_\(alb.id)"
                                    })
                                    .equatable()
                                }
                            }
                            .padding(.horizontal, 24)
                        }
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
                        .frame(height: 190)
                        .padding(.leading, onBack == nil ? 24 : 0)
                    Spacer()
                }

                if !hotSongs.isEmpty {
                    HStack(spacing: 0) {
                        columnHeader
                        Color.clear.frame(width: 1, height: 1)
                        columnHeader
                    }
                    .padding(.horizontal, 12)
                }
            }
            .background(StickyHeaderBackground())
        }
        .padding(.top, 6)
        .task {
            #if DEBUG
            if isPreview {
                artist = ArtistDetailPreviewData.artist
                hotSongs = ArtistDetailPreviewData.hotSongs
                albums = ArtistDetailPreviewData.albums
                isLoading = false
                return
            }
            #endif
            await loadArtist()
        }
    }

    private var columnHeader: some View {
        HStack(spacing: 0) {
            Color.clear.frame(width: 36, height: 1)
            Text("歌曲".localized)
                .padding(.leading, 46)
                .frame(maxWidth: .infinity, alignment: .leading)
            Text("时长".localized)
                .frame(width: 60, alignment: .trailing)
        }
        .font(.system(size: 12, weight: .medium))
        .foregroundStyle(.secondary)
        .padding(.leading, 12)
        .padding(.trailing, 38)
        .padding(.vertical, 8)
        .frame(maxWidth: .infinity)
    }

    private func songColumn(_ songs: [APISong], startIndex: Int) -> some View {
        VStack(spacing: 0) {
            LazyVStack(spacing: 0) {
                ForEach(songs.indices, id: \.self) { index in
                    let song = songs[index]
                    UnifiedSongRow(
                        song: song,
                        index: startIndex + index + 1,
                        allSongs: hotSongs,
                        showArtist: false,
                        showAlbum: false,
                        showAlbumSubtitle: true,
                        showLikeColumn: false,
                        showInlineLike: true,
                        horizontalPadding: 12
                    )
                }
            }
            .measureTableWidth($columnWidth)
        }
        .padding(.trailing, 26)
        .frame(maxWidth: .infinity)
    }

    private var headerSection: some View {
        HStack(spacing: 24) {
            CachedAsyncCoverView(
                urlString: artist?.avatarUrl ?? artist?.coverUrl,
                placeholderIcon: "music.mic",
                targetSize: 160,
                cornerRadius: 12,
                cancelOnDisappear: true,
                fixedSize: true
            )
            .shadow(color: .black.opacity(0.15), radius: 10, y: 4)

            VStack(alignment: .leading, spacing: 6) {
                Text("艺人".localized)
                    .font(.caption.bold())
                    .foregroundStyle(.secondary)
                    .textCase(.uppercase)

                Text(artist?.name ?? "艺人".localized)
                    .font(.system(size: 28, weight: .bold))

                HStack(spacing: 8) {
                    if let songsCount = artist?.musicSize, songsCount > 0 {
                        Text("%d 首单曲".localized(with: songsCount))
                    }
                    if let albumCount = artist?.albumSize, albumCount > 0 {
                        Text("· %d 张专辑".localized(with: albumCount))
                    }
                }
                .font(.system(size: 13))
                .foregroundStyle(.secondary)

                Spacer()

                HStack {
                    Text("热门歌曲".localized)
                        .font(.title2.bold())

                    Button {
                        player.playAll(hotSongs)
                    } label: {
                        HStack(spacing: 4) {
                            Image(systemName: "play.fill")
                                .font(.system(size: 10))
                            Text("播放全部".localized)
                                .font(.system(size: 12, weight: .medium))
                        }
                        .padding(.horizontal, 12)
                        .padding(.vertical, 6)
                        .background(themeManager.accentColor, in: Capsule())
                        .foregroundStyle(.white)
                    }
                    .buttonStyle(.plain)
                }
            }
            .frame(height: 160)
        }
    }

    private func loadArtist() async {
        isLoading = true
        do {
            async let detailTask = NetworkManager.shared.artistDetail(id: artistId)
            async let albumTask = NetworkManager.shared.artistAlbums(id: artistId)
            let (detail, alb) = try await (detailTask, albumTask)
            artist = detail.artist
            hotSongs = detail.hotSongs ?? []
            albums = alb
        } catch {
            AppLogger.ui.error("加载艺人详情失败: \(error.localizedDescription, privacy: .public)")
        }
        isLoading = false
    }
}

#if DEBUG
#Preview("艺人详情页 - 模拟数据") {
    ArtistDetailView(
        artistId: ArtistDetailPreviewData.artist.id,
        selection: .constant(nil),
        isPreview: true
    )
    .environment(PlayerManager())
    .environment(ThemeManager.shared)
    .environment(LanguageManager.shared)
    .frame(width: 1100, height: 720)
}
#endif
