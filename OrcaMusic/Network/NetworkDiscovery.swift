//
//  NetworkDiscovery.swift
//  OrcaMusic
//
//  Created by go love on 10/23/26.
//

import Foundation
@preconcurrency import NeteaseCloudMusicAPI

// MARK: - NetworkManager Discovery & Browse Endpoints Extension

extension NetworkManager {

    // MARK: - Artists

    func topArtists(limit: Int = 30, forceRefresh: Bool = false) async throws -> [APIArtistDetail] {
        try await cachedList("top_artists_\(limit)", ttl: 600, forceRefresh: forceRefresh,
                             request: { try await self.client.topArtists(limit: limit) },
                             extract: { (r: TopArtistsResponse) in r.artists ?? [] })
    }

    /// 按地区查歌手（日韩 = 日本+韩国合并交错）
    func artistsByAreas(_ areas: [ArtistArea], limit: Int = 30) async throws -> [APIArtistDetail] {
        var lists: [[APIArtistDetail]] = []
        for area in areas {
            let list = try await cachedList("artists_area_\(area.rawValue)_\(limit)", ttl: 600,
                                 request: { try await self.client.artistList(area: area, type: .all, limit: limit) },
                                 extract: { (r: TopArtistsResponse) in r.artists ?? [] })
            lists.append(list)
        }
        guard lists.count > 1 else { return lists.first ?? [] }
        var merged: [APIArtistDetail] = []
        var seen: Set<Int> = []
        for i in 0..<(lists.map(\.count).max() ?? 0) {
            for list in lists where i < list.count {
                if seen.insert(list[i].id).inserted { merged.append(list[i]) }
            }
        }
        return Array(merged.prefix(limit))
    }

    func artistDetail(id: Int, forceRefresh: Bool = false) async throws -> ArtistDetailResponse {
        try await cachedValue("artist_detail_\(id)", ttl: 600, forceRefresh: forceRefresh,
                              request: { try await self.client.artists(id: id) },
                              extract: { (r: ArtistDetailResponse) in r })
    }

    func artistAlbums(id: Int, limit: Int = 30, forceRefresh: Bool = false) async throws -> [APIAlbumDetail] {
        try await cachedList("artist_albums_\(id)_\(limit)", ttl: 600, forceRefresh: forceRefresh,
                             request: { try await self.client.artistAlbum(id: id, limit: limit) },
                             extract: { (r: ArtistAlbumResponse) in r.hotAlbums ?? [] })
    }

    // MARK: - Daily Recommend & Personal FM

    func dailyRecommendSongs(forceRefresh: Bool = false) async throws -> [APISong] {
        try await cachedList("daily_recommend_songs", ttl: 600, forceRefresh: forceRefresh,
                             request: { try await self.client.recommendSongs() },
                             extract: { (r: DailySongsResponse) in r.data?.dailySongs ?? [] })
    }

    func personalFm() async throws -> [APISong] {
        let response: PersonalFmResponse = try decodeResponse(try await client.personalFm())
        return response.data ?? []
    }

    func fmTrash(id: Int, alg: String = "RT", time: Int = 25) async throws -> Bool {
        let response: BaseAPIResponse = try decodeResponse(try await client.fmTrash(id: id, alg: alg, time: time))
        return response.code == 200
    }

    // MARK: - Similar Songs & Infinite Roaming

    func simiSongs(id: Int, limit: Int = 30) async throws -> [APISong] {
        try await cachedList("simi_songs_\(id)", ttl: 300,
                             request: { try await self.client.simiSong(id: id, limit: limit) },
                             extract: { (r: SimiSongResponse) in r.songs ?? [] })
    }

    func intelligenceList(id: Int, playlistId: Int, count: Int = 20) async throws -> [APISong] {
        let resp = try await client.playmodeIntelligenceList(id: id, pid: playlistId, sid: id, count: count)
        let response: IntelligenceListResponse = try decodeResponse(resp)
        return (response.data ?? []).compactMap(\.resolvedSong)
    }

    func fetchInfiniteRoamingSongs(
        seedSong: APISong,
        playlistId: Int? = nil,
        excludeSongIds: Set<Int> = []
    ) async -> [APISong] {
        var results: [APISong] = []

        if let pid = playlistId, pid > 0,
           let list = try? await intelligenceList(id: seedSong.id, playlistId: pid), !list.isEmpty {
            results = list
        }
        if results.isEmpty,
           let list = try? await simiSongs(id: seedSong.id, limit: 30), !list.isEmpty {
            results = list
        }
        if results.isEmpty,
           let daily = try? await dailyRecommendSongs(), !daily.isEmpty {
            results = daily.shuffled()
        }

        var seen = excludeSongIds
        seen.insert(seedSong.id)
        return results.filter { seen.insert($0.id).inserted }
    }

    // MARK: - Like Song

    func likeSong(id: Int, like: Bool = true) async throws -> Bool {
        let response: BaseAPIResponse = try decodeResponse(try await client.like(id: id, like: like))
        return response.code == 200
    }

    func likeList(uid: Int) async throws -> [Int] {
        let response: LikeListResponse = try decodeResponse(try await client.likelist(uid: uid))
        return response.ids ?? []
    }

    // MARK: - Albums, Toplist & User Playlists

    func newAlbums(limit: Int = 30, forceRefresh: Bool = false) async throws -> [APIAlbumDetail] {
        try await cachedList("new_albums_\(limit)", ttl: 600, forceRefresh: forceRefresh,
                             request: { try await self.client.albumNew(area: .zh, limit: limit) },
                             extract: { (r: NewAlbumsResponse) in r.albums ?? [] })
    }

    func albumDetail(id: Int, forceRefresh: Bool = false) async throws -> AlbumDetailResponse {
        try await cachedValue("album_detail_\(id)", ttl: 600, forceRefresh: forceRefresh,
                              request: { try await self.client.album(id: id) },
                              extract: { (r: AlbumDetailResponse) in r })
    }

    func toplist(forceRefresh: Bool = false) async throws -> [APIPlaylist] {
        try await cachedList("toplist", ttl: 600, forceRefresh: forceRefresh,
                             request: { try await self.client.toplist() },
                             extract: { (r: ToplistResponse) in r.list ?? [] })
    }

    func userPlaylists(uid: Int, limit: Int = 50, forceRefresh: Bool = false) async throws -> [APIPlaylist] {
        try await cachedList("user_playlists_\(uid)_\(limit)", ttl: 180, forceRefresh: forceRefresh,
                             request: { try await self.client.userPlaylist(uid: uid, limit: limit) },
                             extract: { (r: UserPlaylistResponse) in r.playlist ?? [] })
    }

    // MARK: - DJ Radio

    func djBanners(forceRefresh: Bool = false) async throws -> [APIDJBanner] {
        try await cachedList("dj_banners", ttl: 300, forceRefresh: forceRefresh,
                             request: { try await self.client.djBanner() },
                             extract: { (r: DJBannerResponse) in r.data ?? [] })
    }

    func djRecommend(forceRefresh: Bool = false) async throws -> [APIDJRadio] {
        try await cachedList("dj_recommend", ttl: 300, forceRefresh: forceRefresh,
                             request: { try await self.client.djRecommend() },
                             extract: { (r: DJRecommendResponse) in r.djRadios ?? [] })
    }

    func djProgramToplist(limit: Int = 10, forceRefresh: Bool = false) async throws -> [APIDJToplistItem] {
        try await cachedList("dj_program_toplist_\(limit)", ttl: 300, forceRefresh: forceRefresh,
                             request: { try await self.client.djProgramToplist(limit: limit) },
                             extract: { (r: DJProgramToplistResponse) in r.toplist ?? [] })
    }

    func djCategories(forceRefresh: Bool = false) async throws -> [APIDJCategory] {
        try await cachedList("dj_categories", ttl: 1800, forceRefresh: forceRefresh,
                             request: { try await self.client.djCatelist() },
                             extract: { (r: DJCategoryResponse) in r.categories ?? [] })
    }

    func djRadiosByCategory(typeId: Int, forceRefresh: Bool = false) async throws -> [APIDJRadio] {
        try await cachedList("dj_radios_category_\(typeId)", ttl: 300, forceRefresh: forceRefresh,
                             request: { try await self.client.djRecommendType(cateId: typeId) },
                             extract: { (r: DJRecommendResponse) in r.djRadios ?? [] })
    }

    func djRadioDetail(rid: Int, forceRefresh: Bool = false) async throws -> APIDJRadio? {
        try await cachedValue("dj_radio_detail_\(rid)", ttl: 300, forceRefresh: forceRefresh,
                              shouldCache: { $0 != nil },
                              request: { try await self.client.djDetail(rid: rid) },
                              extract: { (r: DJDetailResponse) in r.data })
    }

    func djRadioPrograms(rid: Int, limit: Int = 50, offset: Int = 0, forceRefresh: Bool = false) async throws -> [APIDJProgram] {
        try await cachedList("dj_programs_\(rid)_\(limit)_\(offset)", ttl: 300, forceRefresh: forceRefresh,
                             request: { try await self.client.djProgram(rid: rid, limit: limit, offset: offset) },
                             extract: { (r: DJProgramResponse) in r.programs ?? [] })
    }

    func djProgramDetail(id: Int) async throws -> APIDJProgram? {
        let response: DJProgramDetailResponse = try decodeResponse(try await client.djProgramDetail(id: id))
        return response.program
    }
}
