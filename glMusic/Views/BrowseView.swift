//
//  BrowseView.swift
//  glMusic
//
//  Created by go love on 11/2/26.
//

import SwiftUI
import os
import NeteaseCloudMusicAPI

/// 榜单浏览视图
struct BrowseView: View {
    @Binding var selection: String?
    @Environment(PlayerManager.self) private var player
    @State private var charts: [APIPlaylist] = BrowseDataCache.store.cached ?? []
    @State private var isLoading = BrowseDataCache.store.cached == nil
    // 从歌手/专辑页返回时页面会重建，选项和列表从会话缓存恢复，不回默认排行榜
    @State private var tab: BrowseTab = BrowseDataCache.sessionTab
    @State private var albums: [APIAlbumDetail] = BrowseDataCache.sessionAlbums
    @State private var artists: [APIArtistDetail] = BrowseDataCache.sessionArtists
    @State private var isLoadingTab = false
    @State private var artistArea: HotArtistArea = BrowseDataCache.sessionArtistArea
    @Namespace private var tabIndicator

    enum BrowseTab: String, CaseIterable {
        case charts = "排行榜"
        case albums = "新碟上架"
        case artists = "热门歌手"
    }

    init(selection: Binding<String?>? = nil) {
        self._selection = selection ?? .constant("browse")
    }

    private let columns = [GridItem(.adaptive(minimum: 160, maximum: 200), spacing: 20)]

    var body: some View {
        ScrollView {
            VStack(alignment: .leading) {
                HStack(alignment: .bottom) {
                    VStack(alignment: .leading, spacing: 4) {
                        Text("排行榜".localized)
                            .font(.largeTitle.bold())
                        Text("实时追踪全网最热音乐趋势".localized)
                            .font(.headline)
                            .foregroundColor(Color.gray)
                         
                    }

                    Spacer()

                    // 自绘分段：选中块滑动过去
                    HStack(spacing: 0) {
                        ForEach(BrowseTab.allCases, id: \.self) { item in
                            Button {
                                withAnimation(.spring(response: 0.35, dampingFraction: 0.85)) {
                                    tab = item
                                }
                            } label: {
                                Text(item.rawValue.localized)
                                    .font(.system(size: 15, weight: tab == item ? .semibold : .regular))
                                    .foregroundStyle(tab == item ? Color.primary : Color.secondary)
                                    .frame(maxWidth: .infinity)
                                    .frame(height: 36)
                                    .background {
                                        if tab == item {
                                            RoundedRectangle(cornerRadius: 9, style: .continuous)
                                                .fill(Color.primary.opacity(0.14))
                                                .shadow(color: .black.opacity(0.18), radius: 3, y: 1)
                                                .matchedGeometryEffect(id: "browseTabIndicator", in: tabIndicator)
                                        }
                                    }
                                    .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    .padding(4)
                    .background(
                        RoundedRectangle(cornerRadius: 12, style: .continuous)
                            .fill(Color.primary.opacity(0.07))
                    )
                    .frame(width: 440)
                }
                .padding(.horizontal, 24)
                .padding(.top, 12)
                .padding(.bottom, 16)
                    

                if isLoading || isLoadingTab {
                    ProgressView("加载中...".localized)
                        .frame(maxWidth: .infinity, minHeight: 200)
                } else {
                    switch tab {
                    case .charts:
                        LazyVGrid(columns: columns, spacing: 24) {
                            ForEach(charts) { chart in
                                BrowseChartCard(
                                    chart: chart,
                                    onSelect: { selection = "playlist_\(chart.id)" },
                                    onPlay: { await player.loadAndPlayPlaylist(id: chart.id) }
                                )
                                .equatable()
                            }
                        }
                        .padding(.horizontal, 24)
                    case .albums:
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
                    case .artists:
                        HotArtistsSection(
                            artists: artists,
                            area: $artistArea,
                            onSelect: { selection = "artist_\($0.id)" },
                            onPlay: { await playArtist($0) }
                        )
                        .padding(.horizontal, 24)
                    }
                }

                Spacer(minLength: 80)
            }
        }
        .task {
            await loadCharts()
            await loadTab(tab)
        }
        .onChange(of: tab) { _, newTab in
            BrowseDataCache.sessionTab = newTab
            Task { await loadTab(newTab) }
        }
        .onChange(of: artistArea) { _, newArea in
            BrowseDataCache.sessionArtistArea = newArea
            Task { await loadArtists() }
        }
    }

    private func loadTab(_ tab: BrowseTab) async {
        switch tab {
        case .charts:
            break
        case .albums where albums.isEmpty:
            isLoadingTab = true
            albums = (try? await NetworkManager.shared.newAlbums(limit: 30)) ?? []
            BrowseDataCache.sessionAlbums = albums
            isLoadingTab = false
        case .artists where artists.isEmpty:
            await loadArtists()
        default:
            break
        }
    }

    private func loadArtists() async {
        isLoadingTab = artists.isEmpty
        let fetched = (try? await NetworkManager.shared.artistsByAreas(artistArea.areas, limit: 30)) ?? []
        if !fetched.isEmpty {
            artists = fetched
            BrowseDataCache.sessionArtists = fetched
        }
        isLoadingTab = false
    }

    private func playArtist(_ artist: APIArtistDetail) async {
        if let detail = try? await NetworkManager.shared.artistDetail(id: artist.id),
           let songs = detail.hotSongs, !songs.isEmpty {
            player.playAll(songs)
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

    private func loadCharts() async {
        if let cached = BrowseDataCache.store.cached, BrowseDataCache.store.isFresh {
            if charts.isEmpty { charts = cached }
            isLoading = false
            return
        }
        if charts.isEmpty { isLoading = true }
        do {
            let fetched = try await NetworkManager.shared.toplist()
            charts = fetched
            BrowseDataCache.store.save(fetched)
        } catch {
            AppLogger.ui.error("BrowseView 加载失败: \(error.localizedDescription, privacy: .public)")
        }
        isLoading = false
    }
}

// MARK: - 热门歌手（按设计图：筛选胶囊 + 前三名大图卡 + 编号小卡）

enum HotArtistArea: String, CaseIterable {
    case all = "全部"
    case zh = "华语"
    case ea = "欧美"
    case jk = "日韩"

    var areas: [ArtistArea] {
        switch self {
        case .all: return [.all]
        case .zh: return [.zh]
        case .ea: return [.ea]
        case .jk: return [.ja, .kr]
        }
    }
}

struct HotArtistsSection: View {
    let artists: [APIArtistDetail]
    @Binding var area: HotArtistArea
    var onSelect: (APIArtistDetail) -> Void
    var onPlay: (APIArtistDetail) async -> Void

    @Environment(ThemeManager.self) private var themeManager
    private var green: Color { themeManager.accentColor }
    private let gridColumns = [GridItem(.adaptive(minimum: 150, maximum: 190), spacing: 16)]

    var body: some View {
        VStack(alignment: .leading, spacing: 20) {
            HStack(spacing: 10) {
                ForEach(HotArtistArea.allCases, id: \.self) { item in
                    Button {
                        withAnimation(.spring(response: 0.35, dampingFraction: 0.85)) { area = item }
                    } label: {
                        Text(item.rawValue.localized)
                            .font(.system(size: 14, weight: area == item ? .semibold : .regular))
                            .foregroundStyle(area == item ? Color.white : Color.secondary)
                            .padding(.horizontal, 18)
                            .padding(.vertical, 7)
                            .background(area == item ? green : Color.clear, in: Capsule())
                            .overlay(Capsule().stroke(Color.primary.opacity(area == item ? 0 : 0.25), lineWidth: 1))
                    }
                    .buttonStyle(.plain)
                }
                Spacer()
            }

            if artists.count >= 3 {
                GeometryReader { geo in
                    let spacing: CGFloat = 16
                    let unit = (geo.size.width - spacing * 2) / 4
                    HStack(spacing: spacing) {
                        heroCard(artists[0], width: unit * 2, height: 300)
                        heroCard(artists[1], width: unit, height: 300)
                        heroCard(artists[2], width: unit, height: 300)
                    }
                }
                .frame(height: 300)
            }

            LazyVGrid(columns: gridColumns, spacing: 16) {
                ForEach(Array(artists.dropFirst(3).enumerated()), id: \.element.id) { index, artist in
                    smallCard(artist, rank: index + 4)
                }
            }
        }
    }

    private func heroCard(_ artist: APIArtistDetail, width: CGFloat, height: CGFloat) -> some View {
        ZStack(alignment: .topLeading) {
            CachedAsyncCoverView(
                urlString: artist.coverUrl ?? artist.avatarUrl,
                placeholderIcon: "music.mic",
                targetSize: width,
                cornerRadius: 16,
                customHeight: height
            )
            LinearGradient(colors: [.clear, .black.opacity(0.35)], startPoint: .center, endPoint: .bottom)
                .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
            Text(artist.name)
                .font(.system(size: 14, weight: .medium))
                .foregroundStyle(green)
                .padding(.horizontal, 14)
                .padding(.vertical, 6)
                .background(Color.black.opacity(0.45), in: Capsule())
                .overlay(Capsule().stroke(green.opacity(0.8), lineWidth: 1))
                .padding(16)
        }
        .frame(width: width, height: height)
        .overlay(alignment: .bottomTrailing) {
            playButton(artist, size: 52)
                .padding(16)
        }
        .contentShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
        .onTapGesture { onSelect(artist) }
    }

    private func smallCard(_ artist: APIArtistDetail, rank: Int) -> some View {
        VStack(spacing: 12) {
            Text(String(format: "%02d", rank))
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(.secondary)
            ZStack(alignment: .bottomTrailing) {
                CachedAsyncCoverView(
                    urlString: artist.avatarUrl ?? artist.coverUrl,
                    placeholderIcon: "person.fill",
                    targetSize: 96,
                    cornerRadius: 48,
                    fixedSize: true
                )
                playButton(artist, size: 30)
            }
            Text(artist.name)
                .font(.system(size: 13, weight: .medium))
                .lineLimit(1)
                .padding(.horizontal, 16)
                .padding(.vertical, 6)
                .overlay(Capsule().stroke(Color.primary.opacity(0.3), lineWidth: 1))
        }
        .padding(.vertical, 18)
        .padding(.horizontal, 10)
        .frame(maxWidth: .infinity)
        .background(Color.primary.opacity(0.05), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        .contentShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
        .onTapGesture { onSelect(artist) }
    }

    private func playButton(_ artist: APIArtistDetail, size: CGFloat) -> some View {
        Button {
            Task { await onPlay(artist) }
        } label: {
            Image(systemName: "play.fill")
                .font(.system(size: size * 0.38, weight: .bold))
                .foregroundStyle(.white)
                .frame(width: size, height: size)
                .background(green, in: Circle())
                .shadow(color: .black.opacity(0.3), radius: 6, y: 2)
        }
        .buttonStyle(.plain)
    }
}

struct BrowseChartCard: View, Equatable {
    let chart: APIPlaylist
    var onSelect: (() -> Void)?
    var onPlay: (() async -> Void)?

    static func == (lhs: BrowseChartCard, rhs: BrowseChartCard) -> Bool {
        lhs.chart.id == rhs.chart.id &&
        lhs.chart.name == rhs.chart.name &&
        lhs.chart.displayCover == rhs.chart.displayCover &&
        lhs.chart.playCount == rhs.chart.playCount
    }

    var body: some View {
        SquareMediaCard(
            coverURL: chart.displayCover,
            placeholderIcon: "music.note.list",
            targetSize: 170,
            fixedWidth: 170,
            hoverDelayMs: 45,
            onSelect: onSelect,
            onPlay: onPlay
        ) {
            VStack(alignment: .leading, spacing: 3) {
                Text(chart.name)
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(.primary)
                    .lineLimit(2)
                    .multilineTextAlignment(.leading)

                if let count = chart.playCount {
                    Text(SharedFormatters.playCount(count) + " " + "次播放".localized)
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
            }
        }
    }
}

@MainActor
enum BrowseDataCache {
    static let store = TimedMemoryCache<[APIPlaylist]>(ttl: 600)
    // 本次运行内记住排行榜页停在哪个选项，返回时恢复
    static var sessionTab: BrowseView.BrowseTab = .charts
    static var sessionAlbums: [APIAlbumDetail] = []
    static var sessionArtists: [APIArtistDetail] = []
    static var sessionArtistArea: HotArtistArea = .all
}
