//
//  HomeView.swift
//  glMusic
//
//  Created by go love on 10/7/26.
//

import SwiftUI
import os

struct HomeView: View {
    @Binding var selection: String?
    @Environment(PlayerManager.self) var player
    @Environment(ThemeManager.self) var themeManager
    @FocusState var focusedId: String?
    @State var banners: [APIBanner] = HomeDataCache.store.cached?.banners ?? []
    @State var playlists: [APIPlaylist] = HomeDataCache.store.cached?.playlists ?? []
    @State var newSongs: [APISong] = HomeDataCache.store.cached?.newSongs ?? []
    @State var artists: [APIArtistDetail] = HomeDataCache.store.cached?.artists ?? []
    @State var albums: [APIAlbumDetail] = HomeDataCache.store.cached?.albums ?? []
    @State var isLoading = HomeDataCache.store.cached == nil
    @State private var errorMsg: String?

    init(selection: Binding<String?>? = nil) {
        self._selection = selection ?? .constant("home")
    }

    let songColumns = [
        GridItem(.flexible(), spacing: 16),
        GridItem(.flexible(), spacing: 16)
    ]

    var body: some View {
        ScrollViewReader { verticalProxy in
            ScrollView {
                VStack(alignment: .leading, spacing: 32) {
                    // MARK: - Title
                    Text("现在就听".localized)
                        .font(.system(size: 32, weight: .bold))
                        .padding(.horizontal, 28)
                        .padding(.top, 16)

                    if isLoading {
                        ProgressView("加载精彩内容...".localized)
                            .frame(maxWidth: .infinity, minHeight: 260)
                    } else if let err = errorMsg {
                        errorView(err)
                    } else {
                        // MARK: - 专属推荐磁贴 (私人 FM 与 每日推荐 30 首)
                        HomeHeroTilesView(selection: $selection)
                            .padding(.horizontal, 28)

                        // MARK: - 焦点推荐 Banners (Apple Music 顶部大卡片)
                        if !banners.isEmpty {
                            ScrollViewReader { bannerProxy in
                                ScrollView(.horizontal, showsIndicators: false) {
                                    HStack(spacing: 20) {
                                        ForEach(banners.indexed(), id: \.index) { item in
                                            let idx = item.index
                                            let banner = item.element
                                            FeaturedBannerCard(
                                                banner: banner,
                                                isFocused: focusedId == "banner_\(idx)"
                                            ) {
                                                focusedId = "banner_\(idx)"
                                                handleBannerClick(banner)
                                            }
                                            .id("banner_\(idx)")
                                            .focusable()
                                            .focused($focusedId, equals: "banner_\(idx)")
                                            .focusEffectDisabled()
                                        }
                                    }
                                    .padding(.horizontal, 28)
                                    .scrollTargetLayout()
                                }
                                .onChange(of: focusedId) { _, newId in
                                    guard let newId, newId.hasPrefix("banner_") else { return }
                                    if let idx = Int(newId.replacingOccurrences(of: "banner_", with: "")) {
                                        let isLast = idx == banners.count - 1
                                        let anchor: UnitPoint = (idx == 0) ? .leading : (isLast ? .trailing : .center)
                                        withAnimation(.easeInOut(duration: 0.28)) {
                                            bannerProxy.scrollTo(newId, anchor: anchor)
                                        }
                                    }
                                }
                            }
                            .id("section_banners")
                        }

                        // MARK: - 推荐歌单
                        if !playlists.isEmpty {
                            VStack(alignment: .leading, spacing: 14) {
                                sectionHeader("推荐歌单".localized) {
                                    selection = "playlistSquare"
                                }
                                ScrollViewReader { playlistProxy in
                                    ScrollView(.horizontal, showsIndicators: false) {
                                        HStack(spacing: 18) {
                                            ForEach(playlists.indexed(), id: \.index) { item in
                                                let idx = item.index
                                                let playlist = item.element
                                                PlaylistCard(
                                                    playlist: playlist,
                                                    isFocused: focusedId == "playlist_\(idx)"
                                                ) {
                                                    focusedId = "playlist_\(idx)"
                                                    selection = "playlist_\(playlist.id)"
                                                }
                                                .id("playlist_\(idx)")
                                                .focusable()
                                                .focused($focusedId, equals: "playlist_\(idx)")
                                                .focusEffectDisabled()
                                            }
                                        }
                                        .padding(.horizontal, 28)
                                        .scrollTargetLayout()
                                    }
                                    .onChange(of: focusedId) { _, newId in
                                        guard let newId, newId.hasPrefix("playlist_") else { return }
                                        if let idx = Int(newId.replacingOccurrences(of: "playlist_", with: "")) {
                                            let isLast = idx == playlists.count - 1
                                            let isFirst = idx == 0
                                            let anchor: UnitPoint = isFirst ? .leading : (isLast ? .trailing : .center)
                                            withAnimation(.easeInOut(duration: 0.28)) {
                                                playlistProxy.scrollTo(newId, anchor: anchor)
                                            }
                                        }
                                    }
                                }
                            }
                            .id("section_playlists")
                        }

                        // MARK: - 新歌推荐 (双列 Apple Music 排版)
                        if !newSongs.isEmpty {
                            VStack(alignment: .leading, spacing: 14) {
                                sectionHeader("新歌速递".localized)
                                LazyVGrid(columns: songColumns, spacing: 4) {
                                    ForEach(newSongs.prefix(12).indexed(), id: \.index) { item in
                                        let idx = item.index
                                        let song = item.element
                                        Button {
                                            focusedId = "song_\(idx)"
                                            player.play(song)
                                        } label: {
                                            NewSongRow(
                                                song: song,
                                                index: idx + 1,
                                                isFocused: focusedId == "song_\(idx)"
                                            )
                                        }
                                        .buttonStyle(.plain)
                                        .id("song_\(idx)")
                                        .focused($focusedId, equals: "song_\(idx)")
                                        .focusEffectDisabled()
                                    }
                                }
                                .padding(.horizontal, 28)
                            }
                            .id("section_newSongs")
                        }

                        // MARK: - 热门歌手 (圆形头像横排)
                        if !artists.isEmpty {
                            VStack(alignment: .leading, spacing: 14) {
                                sectionHeader("热门歌手".localized) {
                                    BrowseDataCache.sessionTab = .artists
                                    selection = "chart"
                                }
                                ScrollView(.horizontal, showsIndicators: false) {
                                    HStack(alignment: .top, spacing: 18) {
                                        ForEach(artists) { artist in
                                            Button {
                                                selection = "artist_\(artist.id)"
                                            } label: {
                                                VStack(spacing: 8) {
                                                    CachedAsyncCoverView(
                                                        urlString: artist.avatarUrl,
                                                        placeholderIcon: "person.fill",
                                                        targetSize: 110,
                                                        cornerRadius: 55,
                                                        cancelOnDisappear: true,
                                                        fixedSize: true
                                                    )
                                                    Text(artist.name)
                                                        .font(.system(size: 13, weight: .medium))
                                                        .foregroundStyle(.primary)
                                                        .lineLimit(1)
                                                }
                                                .frame(width: 120)
                                                .contentShape(Rectangle())
                                            }
                                            .buttonStyle(.plain)
                                        }
                                    }
                                    .padding(.horizontal, 28)
                                }
                            }
                            .id("section_artists")
                        }

                        // MARK: - 新碟上架
                        if !albums.isEmpty {
                            VStack(alignment: .leading, spacing: 14) {
                                sectionHeader("新碟上架".localized) {
                                    BrowseDataCache.sessionTab = .albums
                                    selection = "chart"
                                }
                                ScrollView(.horizontal, showsIndicators: false) {
                                    HStack(alignment: .top, spacing: 18) {
                                        ForEach(albums) { album in
                                            AlbumGridCard(
                                                album: album,
                                                onSelect: { selection = "album_\(album.id)" },
                                                onPlay: { await playAlbum(album) }
                                            )
                                            .equatable()
                                        }
                                    }
                                    .padding(.horizontal, 28)
                                }
                            }
                            .id("section_albums")
                        }
                    }

                    Spacer(minLength: 90)
                }
            }
            .focusable()
            .focusEffectDisabled()
            .onChange(of: focusedId) { _, newId in
                guard let newId else { return }
                withAnimation(.easeInOut(duration: 0.28)) {
                    if newId.hasPrefix("banner_") {
                        verticalProxy.scrollTo("section_banners", anchor: .top)
                    } else if newId.hasPrefix("playlist_") {
                        verticalProxy.scrollTo("section_playlists", anchor: .center)
                    } else if newId.hasPrefix("song_") {
                        verticalProxy.scrollTo(newId, anchor: .center)
                    }
                }
            }
            .onKeyPress(.rightArrow) { moveFocus(direction: .right) }
            .onKeyPress(.leftArrow) { moveFocus(direction: .left) }
            .onKeyPress(.downArrow) { moveFocus(direction: .down) }
            .onKeyPress(.upArrow) { moveFocus(direction: .upward) }
            .onKeyPress(.return) { activateFocusedItem(playOnly: false) }
            .onKeyPress(.space) { activateFocusedItem(playOnly: true) }
            .onKeyPress(.escape) {
                focusedId = nil
                return .handled
            }
        }
        .task { await loadData() }
    }


    private func sectionHeader(_ title: String, onMore: (() -> Void)? = nil) -> some View {
        HStack(alignment: .bottom) {
            Text(title)
                .font(.system(size: 22, weight: .bold))
            Spacer()
            if let onMore {
                Button(action: onMore) {
                    HStack(spacing: 2) {
                        Text("查看更多".localized)
                            .font(.system(size: 13, weight: .medium))
                        Image(systemName: "chevron.right")
                            .font(.system(size: 11, weight: .semibold))
                    }
                    .foregroundStyle(themeManager.accentColor)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
        }
        .padding(.horizontal, 28)
    }

    private func errorView(_ msg: String) -> some View {
        ContentStateView(
            icon: "wifi.slash",
            title: msg,
            iconSize: 40,
            minHeight: 260,
            actionTitle: "重试".localized
        ) {
            Task { await loadData() }
        }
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

    private func loadData() async {
        if let cached = HomeDataCache.store.cached, HomeDataCache.store.isFresh {
            if banners.isEmpty {
                banners = cached.banners
                playlists = cached.playlists
                newSongs = cached.newSongs
                artists = cached.artists
                albums = cached.albums
            }
            isLoading = false
            return
        }

        if banners.isEmpty { isLoading = true }
        errorMsg = nil
        do {
            async let bannersTask = NetworkManager.shared.banner()
            async let playlistsTask = NetworkManager.shared.personalizedPlaylists(limit: 10)
            async let newSongsTask = NetworkManager.shared.personalizedNewSongs()
            async let artistsTask = NetworkManager.shared.topArtists(limit: 20)
            async let albumsTask = NetworkManager.shared.newAlbums(limit: 20)
            let (fetchedBanners, fetchedPL, fetchedNS, fetchedArtists, fetchedAlbums) =
                try await (bannersTask, playlistsTask, newSongsTask, artistsTask, albumsTask)
            let songs = fetchedNS.compactMap(\.asAPISong)
            banners = fetchedBanners
            playlists = fetchedPL
            newSongs = songs
            artists = fetchedArtists
            albums = fetchedAlbums
            HomeDataCache.store.save(.init(
                banners: fetchedBanners, playlists: fetchedPL, newSongs: songs,
                artists: fetchedArtists, albums: fetchedAlbums
            ))
        } catch {
            if banners.isEmpty {
                errorMsg = "无法连接到 API 服务\n请确认 127.0.0.1:3000 已启动".localized
            }
            AppLogger.ui.error("HomeView 加载失败: \(error.localizedDescription, privacy: .public)")
        }
        isLoading = false
    }
}
