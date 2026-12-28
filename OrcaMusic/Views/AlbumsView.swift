//
//  AlbumsView.swift
//  OrcaMusic
//
//  Created by go love on 10/23/26.
//

import SwiftUI
import os

struct AlbumsView: View {
    @Binding var selection: String?
    @Environment(PlayerManager.self) private var player
    @State private var albums: [APIAlbumDetail] = []
    @State private var isLoading = true

    private let columns = [GridItem(.adaptive(minimum: 160, maximum: 200), spacing: 20)]

    init(selection: Binding<String?>? = nil) {
        self._selection = selection ?? .constant("albums")
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                HStack(alignment: .lastTextBaseline) {
                    Text("专辑".localized)
                        .font(.largeTitle.bold())
                    Spacer()
                    if !albums.isEmpty {
                        Text(String(format: "%d 张新碟".localized, albums.count))
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                    }
                }
                .padding(.horizontal, 24)
                .padding(.top, 12)

                if isLoading {
                    ProgressView("加载中...".localized)
                        .frame(maxWidth: .infinity, minHeight: 200)
                } else {
                    LazyVGrid(columns: columns, spacing: 24) {
                        ForEach(albums) { album in
                            AlbumGridCard(
                                album: album,
                                onSelect: { selection = "album_\(album.id)" },
                                onPlay: { await playAlbum(album) }
                            )
                            .equatable()
                        }
                    }
                    .padding(.horizontal, 24)
                }

                Spacer(minLength: 80)
            }
        }
        .task { await loadAlbums() }
    }

    private func loadAlbums() async {
        isLoading = true
        do {
            albums = try await NetworkManager.shared.newAlbums(limit: 30)
        } catch {
            AppLogger.ui.error("AlbumsView 加载失败: \(error.localizedDescription, privacy: .public)")
        }
        isLoading = false
    }

    private func playAlbum(_ album: APIAlbumDetail) async {
        do {
            let detail = try await NetworkManager.shared.albumDetail(id: album.id)
            if let songs = detail.songs, !songs.isEmpty {
                player.playAll(songs)
            }
        } catch {
            AppLogger.ui.error("加载专辑失败: \(error.localizedDescription, privacy: .public)")
        }
    }
}

struct AlbumGridCard: View, Equatable {
    let album: APIAlbumDetail
    var onSelect: (() -> Void)?
    var onPlay: (() async -> Void)?

    static func == (lhs: AlbumGridCard, rhs: AlbumGridCard) -> Bool {
        lhs.album.id == rhs.album.id &&
        lhs.album.name == rhs.album.name &&
        lhs.album.coverUrl == rhs.album.coverUrl &&
        lhs.album.picUrl == rhs.album.picUrl &&
        lhs.album.artist?.name == rhs.album.artist?.name
    }

    var body: some View {
        SquareMediaCard(
            coverURL: album.coverUrl ?? album.picUrl,
            placeholderIcon: "music.note",
            targetSize: 170,
            fixedWidth: 170,
            hoverDelayMs: 150,
            onSelect: onSelect,
            onPlay: onPlay
        ) {
            VStack(alignment: .leading, spacing: 2) {
                Text(album.name)
                    .font(.system(size: 13, weight: .medium))
                    .foregroundStyle(.primary)
                    .lineLimit(1)
                Text(album.artist?.name ?? "")
                    .font(.system(size: 12))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
        }
    }
}

#Preview {
    AlbumsView()
        .environment(PlayerManager())
        .environment(ThemeManager.shared)
        .environment(LanguageManager.shared)
}
