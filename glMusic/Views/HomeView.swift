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
    @State var banners: [APIBanner] = HomeDataCache.shared.cachedData?.banners ?? []
    @State var playlists: [APIPlaylist] = HomeDataCache.shared.cachedData?.playlists ?? []
    @State var newSongs: [APISong] = HomeDataCache.shared.cachedData?.newSongs ?? []
    @State var isLoading = HomeDataCache.shared.cachedData == nil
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
                                sectionHeader("推荐歌单".localized)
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


    private func sectionHeader(_ title: String) -> some View {
        Text(title)
            .font(.system(size: 22, weight: .bold))
            .padding(.horizontal, 28)
    }

    private func errorView(_ msg: String) -> some View {
        VStack(spacing: 14) {
            Image(systemName: "wifi.slash")
                .font(.system(size: 40))
                .foregroundStyle(.tertiary)
            Text(msg)
                .font(.headline)
                .foregroundStyle(.secondary)
            Button("重试".localized) { Task { await loadData() } }
                .buttonStyle(.bordered)
        }
        .frame(maxWidth: .infinity, minHeight: 260)
    }

    private func loadData() async {
        if let cached = HomeDataCache.shared.cachedData, HomeDataCache.shared.isFresh {
            if banners.isEmpty {
                banners = cached.banners
                playlists = cached.playlists
                newSongs = cached.newSongs
            }
            isLoading = false
            return
        }

        if banners.isEmpty {
            isLoading = true
        }
        errorMsg = nil
        do {
            async let bannersTask = NetworkManager.shared.banner()
            async let playlistsTask = NetworkManager.shared.personalizedPlaylists(limit: 10)
            async let newSongsTask = NetworkManager.shared.personalizedNewSongs()
            let (fetchedBanners, fetchedPL, fetchedNS) = try await (bannersTask, playlistsTask, newSongsTask)
            let songs = fetchedNS.compactMap(\.asAPISong)
            banners = fetchedBanners
            playlists = fetchedPL
            newSongs = songs
            HomeDataCache.shared.save(banners: fetchedBanners, playlists: fetchedPL, newSongs: songs)
        } catch {
            if banners.isEmpty {
                errorMsg = "无法连接到 API 服务\n请确认 127.0.0.1:3000 已启动".localized
            }
            AppLogger.ui.error("HomeView 加载失败: \(error.localizedDescription, privacy: .public)")
        }
        isLoading = false
    }
}
