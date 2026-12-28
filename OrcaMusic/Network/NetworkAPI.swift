//
//  NetworkAPI.swift
//  OrcaMusic
//
//  Created by go love on 10/23/26.
//

import Foundation
import AVFoundation
import os
@preconcurrency import NeteaseCloudMusicAPI

// MARK: - NetworkManager Core API Endpoints Extension

extension NetworkManager {

    // MARK: - Search

    func search(keywords: String, limit: Int = 30, offset: Int = 0) async throws -> [APISong] {
        let resp = try await client.cloudsearch(keywords: keywords, type: .single, limit: limit, offset: offset)
        let response: SearchResponse = try decodeResponse(resp)
        return response.result?.songs ?? []
    }

    func hotSearch(forceRefresh: Bool = false) async throws -> [HotSearchItem] {
        try await cachedList("hot_search", ttl: 300, forceRefresh: forceRefresh,
                             request: { try await self.client.searchHotDetail() },
                             extract: { (r: HotSearchResponse) in r.data ?? [] })
    }

    // MARK: - Song URL（直连解析 + 智能解灰 + 音频规格提取）

    func songURL(
        id: Int,
        level: String = "exhigh",
        title: String? = nil,
        artist: String? = nil
    ) async throws -> String? {
        try await songURLWithSpec(id: id, level: level, title: title, artist: artist).url
    }

    func songURLWithSpec(
        id: Int,
        level: String = "exhigh",
        title: String? = nil,
        artist: String? = nil
    ) async throws -> (url: String?, spec: AudioQualitySpec) {
        let qualityLevel = SoundQualityType(rawValue: level) ?? .exhigh
        let resp = try await client.songUrlV1(ids: [id], level: qualityLevel)
        let firstData = (resp.body["data"] as? [[String: Any]])?.first
        var rawUrlString = firstData?["url"] as? String ?? ""

        let defaultBitrate = qualityLevel == .hires ? 1_411_200 : (qualityLevel == .lossless ? 850_000 : 320_000)
        let bitrate = firstData?["br"] as? Int ?? defaultBitrate
        let size = (firstData?["size"] as? Int64) ?? Int64((firstData?["size"] as? Int) ?? 0)
        let actualLevel = (firstData?["level"] as? String) ?? level
        let format = (firstData?["type"] as? String)?.uppercased()
            ?? ((actualLevel == "hires" || actualLevel == "lossless") ? "FLAC" : "MP3")

        let isHiRes = actualLevel == "hires" || actualLevel == "jymaster" || bitrate >= 1_000_000
        let remainTime = (firstData?["freeTimeTrialPrivilege"] as? [String: Any])?["remainTime"] as? Int ?? 0
        let hasTrialInfo = firstData?["freeTrialInfo"] != nil && !(firstData?["freeTrialInfo"] is NSNull)
        let isSnippet = remainTime > 0 || hasTrialInfo || rawUrlString.isEmpty

        var spec = AudioQualitySpec(
            level: actualLevel,
            format: format,
            bitrate: bitrate,
            sampleRate: isHiRes ? 96_000 : 44_100,
            bitDepth: isHiRes ? 24 : 16,
            size: size,
            isTrial: isSnippet && !rawUrlString.isEmpty,
            sourceName: (isSnippet && !rawUrlString.isEmpty) ? "网易云试听".localized : "网易云官方".localized
        )

        let unblockConfig = currentUnblockConfiguration()
        if isSnippet && unblockConfig.enabled && !unblockConfig.manager.sources.isEmpty {
            AppLogger.network.debug("检测到试听或空链接 (songId=\(id), remainTime=\(remainTime)s)，启动智能换源")
            if let unblocked = await matchUnblockSource(
                id: id,
                qualityLevel: qualityLevel,
                title: title,
                artist: artist,
                manager: unblockConfig.manager
            ) {
                AppLogger.network.debug("智能换源成功: songId=\(id) platform=\(unblocked.platform, privacy: .public)")
                rawUrlString = unblocked.url
                spec = Self.specFromUnblockResult(unblocked)
            }
        }

        if rawUrlString.isEmpty,
           let fallbackResp = try? await client.songUrl(ids: [id], br: 320_000),
           let first = (fallbackResp.body["data"] as? [[String: Any]])?.first,
           let fallbackUrl = first["url"] as? String, !fallbackUrl.isEmpty {
            let fallbackRemain = (first["freeTimeTrialPrivilege"] as? [String: Any])?["remainTime"] as? Int ?? 0
            let fallbackTrial = first["freeTrialInfo"] != nil && !(first["freeTrialInfo"] is NSNull)
            let isFallbackSnippet = fallbackRemain > 0 || fallbackTrial
            rawUrlString = fallbackUrl
            spec = AudioQualitySpec(
                level: "exhigh",
                format: "MP3",
                bitrate: first["br"] as? Int ?? 320_000,
                sampleRate: 44_100,
                bitDepth: 16,
                size: (first["size"] as? Int64) ?? Int64((first["size"] as? Int) ?? 0),
                isTrial: isFallbackSnippet,
                sourceName: isFallbackSnippet ? "网易云试听".localized : "网易云官方".localized
            )
        }

        return (normalizeAudioURL(rawUrlString), spec)
    }

    private func matchUnblockSource(
        id: Int,
        qualityLevel: SoundQualityType,
        title: String?,
        artist: String?,
        manager: UnblockManager
    ) async -> UnblockResult? {
        var resolvedTitle = title?.trimmingCharacters(in: .whitespacesAndNewlines)
        var resolvedArtist = artist?.trimmingCharacters(in: .whitespacesAndNewlines)

        if (resolvedTitle?.isEmpty != false) || (resolvedArtist?.isEmpty != false) {
            if let detail = try? await songDetail(ids: [id]).first {
                if resolvedTitle?.isEmpty != false { resolvedTitle = detail.name }
                if resolvedArtist?.isEmpty != false { resolvedArtist = detail.displayArtist }
            }
        }

        // 期望时长用于识别换源返回的试听片段
        var expectedDuration: Double = 0
        if let detail = try? await songDetail(ids: [id]).first {
            expectedDuration = Double(detail.durationMs) / 1000.0
        }
        let validator: @Sendable (UnblockResult) async -> Bool = { result in
            guard Self.isPlayableRemoteURL(result.url) else { return false }
            return await Self.isFullLength(urlString: result.url, expectedDuration: expectedDuration)
        }

        let targetQuality = Self.unblockQualityString(for: qualityLevel)
        if let result = await manager.matchVerified(
            id: id,
            title: resolvedTitle,
            artist: resolvedArtist,
            quality: targetQuality,
            validator: validator
        ) {
            return result
        }

        if targetQuality != "320",
           let fallbackResult = await manager.matchVerified(
               id: id,
               title: resolvedTitle,
               artist: resolvedArtist,
               quality: "320",
               validator: validator
           ) {
            return fallbackResult
        }

        return nil
    }


    /// 换源链接时长校验：明显短于歌曲时长判定为试听片段；读不到时长则放行
    nonisolated static func isFullLength(urlString: String, expectedDuration: Double) async -> Bool {
        guard expectedDuration > 60, let url = URL(string: urlString) else { return true }
        let asset = AVURLAsset(url: url)
        let duration = try? await asset.load(.duration)
        guard let seconds = duration?.seconds, seconds.isFinite, seconds > 0 else { return true }
        return seconds >= expectedDuration * 0.8
    }

    nonisolated static func unblockQualityString(for quality: SoundQualityType) -> String {
        switch quality {
        case .standard:
            return "128"
        case .exhigh:
            return "320"
        case .lossless:
            return "flac"
        case .hires, .jyeffect, .sky, .jymaster:
            return "999"
        }
    }

    nonisolated static func isPlayableRemoteURL(_ raw: String) -> Bool {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty,
              let url = URL(string: trimmed),
              let scheme = url.scheme?.lowercased(),
              scheme == "http" || scheme == "https",
              let host = url.host, !host.isEmpty else {
            return false
        }
        return true
    }

    nonisolated static func specFromUnblockResult(_ result: UnblockResult) -> AudioQualitySpec {
        let q = result.quality.lowercased()
        let ext = URL(string: result.url)?.pathExtension.lowercased() ?? ""
        let isDefinitelyLossy = (ext == "mp3" || ext == "aac" || ext == "m4a" || ext == "ogg")

        if !isDefinitelyLossy {
            switch q {
            case "999", "flac24bit", "hires", "master", "atmos":
                return AudioQualitySpec(
                    level: "hires",
                    format: "FLAC",
                    bitrate: 1_411_200,
                    sampleRate: 96_000,
                    bitDepth: 24,
                    size: 0,
                    isTrial: false,
                    sourceName: result.platform
                )
            case "flac", "740", "lossless":
                return AudioQualitySpec(
                    level: "lossless",
                    format: "FLAC",
                    bitrate: 850_000,
                    sampleRate: 44_100,
                    bitDepth: 16,
                    size: 0,
                    isTrial: false,
                    sourceName: result.platform
                )
            default:
                break
            }
        }

        if q == "128" || q == "128k" {
            return AudioQualitySpec(
                level: "standard",
                format: "MP3",
                bitrate: 128_000,
                sampleRate: 44_100,
                bitDepth: 16,
                size: 0,
                isTrial: false,
                sourceName: result.platform
            )
        }

        return AudioQualitySpec(
            level: "exhigh",
            format: isDefinitelyLossy && !ext.isEmpty ? ext.uppercased() : "MP3",
            bitrate: 320_000,
            sampleRate: 44_100,
            bitDepth: 16,
            size: 0,
            isTrial: false,
            sourceName: result.platform
        )
    }

    private func normalizeAudioURL(_ urlStr: String?) -> String? {
        guard let urlStr, !urlStr.isEmpty else { return nil }
        guard let url = URL(string: urlStr), let host = url.host?.lowercased() else { return urlStr }
        if url.scheme?.lowercased() == "http" && (host.hasSuffix(".music.126.net") || host == "music.126.net") {
            return urlStr.httpsURL
        }
        return urlStr
    }

    func songDetail(ids: [Int]) async throws -> [APISong] {
        guard !ids.isEmpty else { return [] }
        let resp = try await client.songDetail(ids: ids)
        let response: SongDetailResponse = try decodeResponse(resp)
        return response.songs ?? []
    }

    // MARK: - Lyrics

    func lyrics(id: Int) async throws -> LyricResponse {
        try await APICache.shared.getOrFetch("lyrics_new_\(id)", ttl: 1800) {
            do {
                return try self.decodeResponse(try await self.client.lyricNew(id: id))
            } catch {
                return try self.decodeResponse(try await self.client.lyric(id: id))
            }
        }
    }

    // MARK: - Recommendations & Playlists

    func personalizedPlaylists(limit: Int = 10, forceRefresh: Bool = false) async throws -> [APIPlaylist] {
        try await cachedList("personalized_playlists_\(limit)", ttl: 300, forceRefresh: forceRefresh,
                             request: { try await self.client.personalized(limit: limit) },
                             extract: { (r: PersonalizedResponse) in r.result ?? [] })
    }

    func officialPlaylists(
        cat: String = "精选",
        limit: Int = 60,
        offset: Int = 0,
        forceRefresh: Bool = false
    ) async throws -> [APIPlaylist] {
        if cat == "精选" || cat == "全部" {
            return try await cachedList(
                "official_playlists_\(cat)_\(limit)_\(offset)", ttl: 300, forceRefresh: forceRefresh,
                request: { try await self.client.userPlaylist(uid: 1_463_586_082, limit: limit, offset: offset) },
                extract: { (r: UserPlaylistResponse) in (r.playlist ?? []).filter { $0.id != 0 } }
            )
        }
        return try await cachedList(
            "official_cat_playlists_\(cat)_\(limit)_\(offset)", ttl: 300, forceRefresh: forceRefresh,
            request: { try await self.client.topPlaylist(cat: cat, limit: max(limit, 50), offset: offset) },
            extract: { (r: TopPlaylistResponse) in (r.playlists ?? []).filter(\.isOfficial) }
        )
    }

    func playlistHotTags(forceRefresh: Bool = false) async throws -> [APIPlaylistTag] {
        try await cachedList("playlist_hot_tags", ttl: 600, forceRefresh: forceRefresh,
                             request: { try await self.client.playlistHot() },
                             extract: { (r: PlaylistHotTagsResponse) in r.tags ?? [] })
    }

    func personalizedNewSongs(forceRefresh: Bool = false) async throws -> [NewSongWrapper] {
        try await cachedList("personalized_newsongs", ttl: 300, forceRefresh: forceRefresh,
                             request: { try await self.client.personalizedNewsong(limit: 10) },
                             extract: { (r: PersonalizedNewSongResponse) in r.result ?? [] })
    }

    func banner(forceRefresh: Bool = false) async throws -> [APIBanner] {
        try await cachedList("banners", ttl: 300, forceRefresh: forceRefresh,
                             request: { try await self.client.banner(type: .pc) },
                             extract: { (r: BannerResponse) in r.banners ?? [] })
    }

    func playlistDetail(id: Int, forceRefresh: Bool = false) async throws -> APIPlaylist? {
        try await cachedValue("playlist_detail_\(id)", ttl: 300, forceRefresh: forceRefresh,
                              shouldCache: { $0 != nil },
                              request: { try await self.client.playlistDetail(id: id) },
                              extract: { (r: PlaylistDetailFullResponse) in r.playlist })
    }

    func playlistTracks(id: Int, limit: Int = 50, offset: Int = 0, forceRefresh: Bool = false) async throws -> [APISong] {
        try await cachedList("playlist_tracks_\(id)_\(limit)_\(offset)", ttl: 300, forceRefresh: forceRefresh,
                             request: { try await self.client.playlistTrackAll(id: id, limit: limit, offset: offset) },
                             extract: { (r: PlaylistTracksResponse) in r.songs ?? [] })
    }
}
