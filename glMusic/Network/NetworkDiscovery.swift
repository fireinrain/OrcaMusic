//
//  NetworkDiscovery.swift
//  glMusic
//
//  Created by go love on 10/23/26.
//

import Foundation
@preconcurrency import NeteaseCloudMusicAPI

// MARK: - NetworkManager Discovery & Browse Endpoints Extension

extension NetworkManager {

    // MARK: - Artists (带内存缓存)

    func topArtists(limit: Int = 30, forceRefresh: Bool = false) async throws -> [APIArtistDetail] {
        try await APICache.shared.getOrFetch(
            "top_artists_\(limit)",
            ttl: 600,
            forceRefresh: forceRefresh,
            shouldCache: { !$0.isEmpty }
        ) {
            let resp = try await self.client.topArtists(limit: limit)
            let response: TopArtistsResponse = try self.decodeResponse(resp)
            return response.artists ?? []
        }
    }

    func artistDetail(id: Int, forceRefresh: Bool = false) async throws -> ArtistDetailResponse {
        try await APICache.shared.getOrFetch(
            "artist_detail_\(id)",
            ttl: 600,
            forceRefresh: forceRefresh
        ) {
            let resp = try await self.client.artists(id: id)
            return try self.decodeResponse(resp)
        }
    }

    func artistAlbums(id: Int, limit: Int = 30, forceRefresh: Bool = false) async throws -> [APIAlbumDetail] {
        try await APICache.shared.getOrFetch(
            "artist_albums_\(id)_\(limit)",
            ttl: 600,
            forceRefresh: forceRefresh,
            shouldCache: { !$0.isEmpty }
        ) {
            let resp = try await self.client.artistAlbum(id: id, limit: limit)
            let response: ArtistAlbumResponse = try self.decodeResponse(resp)
            return response.hotAlbums ?? []
        }
    }

    // MARK: - Daily Recommend Songs

    func dailyRecommendSongs(forceRefresh: Bool = false) async throws -> [APISong] {
        try await APICache.shared.getOrFetch(
            "daily_recommend_songs",
            ttl: 600,
            forceRefresh: forceRefresh,
            shouldCache: { !$0.isEmpty }
        ) {
            let resp = try await self.client.recommendSongs()
            let response: DailySongsResponse = try self.decodeResponse(resp)
            return response.data?.dailySongs ?? []
        }
    }

    // MARK: - Personal FM (私人 FM)

    func personalFm() async throws -> [APISong] {
        let resp = try await client.personalFm()
        let response: PersonalFmResponse = try decodeResponse(resp)
        return response.data ?? []
    }

    func fmTrash(id: Int, alg: String = "RT", time: Int = 25) async throws -> Bool {
        let resp = try await client.fmTrash(id: id, alg: alg, time: time)
        let response: BaseAPIResponse = try decodeResponse(resp)
        return (response.code == 200)
    }

    // MARK: - Similar Songs & Infinite Roaming (相似歌曲与心动模式漫游)

    func simiSongs(id: Int, limit: Int = 30) async throws -> [APISong] {
        try await APICache.shared.getOrFetch(
            "simi_songs_\(id)",
            ttl: 300,
            shouldCache: { !$0.isEmpty }
        ) {
            let resp = try await self.client.simiSong(id: id, limit: limit)
            let response: SimiSongResponse = try self.decodeResponse(resp)
            return response.songs ?? []
        }
    }

    func intelligenceList(id: Int, playlistId: Int, count: Int = 20) async throws -> [APISong] {
        let resp = try await client.playmodeIntelligenceList(id: id, pid: playlistId, sid: id, count: count)
        let response: IntelligenceListResponse = try decodeResponse(resp)
        let res = (response.data ?? []).compactMap(\.resolvedSong)
        return res
    }

    /// 根据给定的种子歌曲和上下文歌单，自动获取高质量相似流歌曲 (去除已在播放列表中的歌曲)
    func fetchInfiniteRoamingSongs(
        seedSong: APISong,
        playlistId: Int? = nil,
        excludeSongIds: Set<Int> = []
    ) async -> [APISong] {
        var results: [APISong] = []

        // 1. 如果有歌单上下文，优先尝试心动模式智能算法
        if let pid = playlistId, pid > 0 {
            if let list = try? await intelligenceList(id: seedSong.id, playlistId: pid), !list.isEmpty {
                results = list
            }
        }

        // 2. 如果无歌单上下文或智能接口未返回，尝试相似歌曲推荐
        if results.isEmpty {
            if let list = try? await simiSongs(id: seedSong.id, limit: 30), !list.isEmpty {
                results = list
            }
        }

        // 3. 兜底保障：若冷门歌曲无相似歌曲，请求每日推荐补充，确保无限流「永不停止」
        if results.isEmpty {
            if let daily = try? await dailyRecommendSongs(), !daily.isEmpty {
                results = daily.shuffled()
            }
        }

        // 过滤已存在歌曲和种子本身
        var seen = excludeSongIds
        seen.insert(seedSong.id)
        var filtered: [APISong] = []
        for songItem in results where !seen.contains(songItem.id) {
            seen.insert(songItem.id)
            filtered.append(songItem)
        }

        return filtered
    }

    // MARK: - Like Song

    func likeSong(id: Int, like: Bool = true) async throws -> Bool {
        let resp = try await client.like(id: id, like: like)
        let response: BaseAPIResponse = try decodeResponse(resp)
        return response.code == 200
    }

    func likeList(uid: Int) async throws -> [Int] {
        let resp = try await client.likelist(uid: uid)
        let response: LikeListResponse = try decodeResponse(resp)
        return response.ids ?? []
    }

    // MARK: - Albums (带内存缓存)

    func newAlbums(limit: Int = 30, forceRefresh: Bool = false) async throws -> [APIAlbumDetail] {
        try await APICache.shared.getOrFetch(
            "new_albums_\(limit)",
            ttl: 600,
            forceRefresh: forceRefresh,
            shouldCache: { !$0.isEmpty }
        ) {
            let resp = try await self.client.albumNew(area: .zh, limit: limit)
            let response: NewAlbumsResponse = try self.decodeResponse(resp)
            return response.albums ?? []
        }
    }

    func albumDetail(id: Int, forceRefresh: Bool = false) async throws -> AlbumDetailResponse {
        try await APICache.shared.getOrFetch(
            "album_detail_\(id)",
            ttl: 600,
            forceRefresh: forceRefresh
        ) {
            let resp = try await self.client.album(id: id)
            return try self.decodeResponse(resp)
        }
    }

    // MARK: - Toplist (带内存缓存)

    func toplist(forceRefresh: Bool = false) async throws -> [APIPlaylist] {
        try await APICache.shared.getOrFetch(
            "toplist",
            ttl: 600,
            forceRefresh: forceRefresh,
            shouldCache: { !$0.isEmpty }
        ) {
            let resp = try await self.client.toplist()
            let response: ToplistResponse = try self.decodeResponse(resp)
            return response.list ?? []
        }
    }

    // MARK: - User Playlists

    func userPlaylists(uid: Int, limit: Int = 50, forceRefresh: Bool = false) async throws -> [APIPlaylist] {
        try await APICache.shared.getOrFetch(
            "user_playlists_\(uid)_\(limit)",
            ttl: 180,
            forceRefresh: forceRefresh,
            shouldCache: { !$0.isEmpty }
        ) {
            let resp = try await self.client.userPlaylist(uid: uid, limit: limit)
            let response: UserPlaylistResponse = try self.decodeResponse(resp)
            return response.playlist ?? []
        }
    }

    // MARK: - DJ Radio (广播 / 电台 / 播客，带内存缓存)

    func djBanners(forceRefresh: Bool = false) async throws -> [APIDJBanner] {
        try await APICache.shared.getOrFetch(
            "dj_banners",
            ttl: 300,
            forceRefresh: forceRefresh,
            shouldCache: { !$0.isEmpty }
        ) {
            let resp = try await self.client.djBanner()
            let response: DJBannerResponse = try self.decodeResponse(resp)
            return response.data ?? []
        }
    }

    func djRecommend(forceRefresh: Bool = false) async throws -> [APIDJRadio] {
        try await APICache.shared.getOrFetch(
            "dj_recommend",
            ttl: 300,
            forceRefresh: forceRefresh,
            shouldCache: { !$0.isEmpty }
        ) {
            let resp = try await self.client.djRecommend()
            let response: DJRecommendResponse = try self.decodeResponse(resp)
            return response.djRadios ?? []
        }
    }

    func djProgramToplist(limit: Int = 10, forceRefresh: Bool = false) async throws -> [APIDJToplistItem] {
        try await APICache.shared.getOrFetch(
            "dj_program_toplist_\(limit)",
            ttl: 300,
            forceRefresh: forceRefresh,
            shouldCache: { !$0.isEmpty }
        ) {
            let resp = try await self.client.djProgramToplist(limit: limit)
            let response: DJProgramToplistResponse = try self.decodeResponse(resp)
            return response.toplist ?? []
        }
    }

    func djCategories(forceRefresh: Bool = false) async throws -> [APIDJCategory] {
        try await APICache.shared.getOrFetch(
            "dj_categories",
            ttl: 1800,
            forceRefresh: forceRefresh,
            shouldCache: { !$0.isEmpty }
        ) {
            let resp = try await self.client.djCatelist()
            let response: DJCategoryResponse = try self.decodeResponse(resp)
            return response.categories ?? []
        }
    }

    func djRadiosByCategory(typeId: Int, forceRefresh: Bool = false) async throws -> [APIDJRadio] {
        try await APICache.shared.getOrFetch(
            "dj_radios_category_\(typeId)",
            ttl: 300,
            forceRefresh: forceRefresh,
            shouldCache: { !$0.isEmpty }
        ) {
            let resp = try await self.client.djRecommendType(cateId: typeId)
            let response: DJRecommendResponse = try self.decodeResponse(resp)
            return response.djRadios ?? []
        }
    }

    func djRadioDetail(rid: Int, forceRefresh: Bool = false) async throws -> APIDJRadio? {
        try await APICache.shared.getOrFetch(
            "dj_radio_detail_\(rid)",
            ttl: 300,
            forceRefresh: forceRefresh,
            shouldCache: { $0 != nil }
        ) {
            let resp = try await self.client.djDetail(rid: rid)
            let response: DJDetailResponse = try self.decodeResponse(resp)
            return response.data
        }
    }

    func djRadioPrograms(
        rid: Int,
        limit: Int = 50,
        offset: Int = 0,
        forceRefresh: Bool = false
    ) async throws -> [APIDJProgram] {
        try await APICache.shared.getOrFetch(
            "dj_programs_\(rid)_\(limit)_\(offset)",
            ttl: 300,
            forceRefresh: forceRefresh,
            shouldCache: { !$0.isEmpty }
        ) {
            let resp = try await self.client.djProgram(rid: rid, limit: limit, offset: offset)
            let response: DJProgramResponse = try self.decodeResponse(resp)
            return response.programs ?? []
        }
    }

    func djProgramDetail(id: Int) async throws -> APIDJProgram? {
        let resp = try await client.djProgramDetail(id: id)
        let response: DJProgramDetailResponse = try decodeResponse(resp)
        return response.program
    }
}
