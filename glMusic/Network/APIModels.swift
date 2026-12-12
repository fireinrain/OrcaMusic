//
//  APIModels.swift
//  glMusic
//
//  Created by go love on 10/23/26.
//

import Foundation

// MARK: - Safe URL & Image Helpers

nonisolated extension String {
    /// 确保图片与网络资源使用安全 HTTPS 协议，避免 macOS 沙盒 ATS 拦截
    var httpsURL: String {
        guard hasPrefix("http://") else { return self }
        return "https://" + dropFirst(7)
    }

    /// 识别网易云通用的占位人影/未上传头像默认图片（如 /0.jpg 或 5639395138885805）
    var isNetEasePlaceholderImage: Bool {
        contains("/0.jpg") || contains("5639395138885805")
    }
}

nonisolated enum SafeURLHelper {
    /// 从多个候选图片链接中择优选用真实图片并转为安全 HTTPS 协议
    static func chooseImage(from candidates: [String?]) -> String? {
        let valid = candidates.compactMap { $0?.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty }
        for candidate in valid where !candidate.isNetEasePlaceholderImage {
            return candidate.httpsURL
        }
        return valid.first?.httpsURL
    }
}

// MARK: - Song

nonisolated struct APISong: Codable, Identifiable, Hashable, Sendable {
    let id: Int
    let name: String
    let artists: [APIArtistBrief]?
    let album: APIAlbumBrief?
    let duration: Int?                   // duration in ms

    init(id: Int, name: String, artists: [APIArtistBrief]?, album: APIAlbumBrief?, duration: Int?) {
        self.id = id
        self.name = name
        self.artists = artists
        self.album = album
        self.duration = duration
    }

    enum CodingKeys: String, CodingKey {
        case id, name
        case artists
        case arKey = "ar"
        case album
        case alKey = "al"
        case duration
        case dtKey = "dt"
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.decode(Int.self, forKey: .id)
        name = try container.decodeIfPresent(String.self, forKey: .name) ?? ""
        artists = try container.decodeIfPresent([APIArtistBrief].self, forKey: .arKey)
            ?? container.decodeIfPresent([APIArtistBrief].self, forKey: .artists)
        album = try container.decodeIfPresent(APIAlbumBrief.self, forKey: .alKey)
            ?? container.decodeIfPresent(APIAlbumBrief.self, forKey: .album)
        duration = try container.decodeIfPresent(Int.self, forKey: .dtKey)
            ?? container.decodeIfPresent(Int.self, forKey: .duration)
    }

    func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(id, forKey: .id)
        try container.encode(name, forKey: .name)
        try container.encodeIfPresent(artists, forKey: .arKey)
        try container.encodeIfPresent(album, forKey: .alKey)
        try container.encodeIfPresent(duration, forKey: .dtKey)
    }

    var displayArtist: String {
        let names = (artists ?? []).compactMap(\.name).filter { !$0.trimmingCharacters(in: .whitespaces).isEmpty }
        return names.isEmpty ? "未知艺人" : names.joined(separator: " / ")
    }
    var displayAlbum: String { album?.name ?? "" }
    var coverUrl: String? { album?.picUrl?.httpsURL }
    var durationMs: Int { duration ?? 0 }

    var durationText: String {
        let totalSeconds = durationMs / 1000
        return String(format: "%d:%02d", totalSeconds / 60, totalSeconds % 60)
    }

    func hash(into hasher: inout Hasher) { hasher.combine(id) }
    static func == (lhs: APISong, rhs: APISong) -> Bool { lhs.id == rhs.id }
}

nonisolated struct APIArtistBrief: Codable, Identifiable, Hashable, Sendable {
    let id: Int?
    let name: String?
    let picUrl: String?
    var img1v1Url: String?

    var avatarUrl: String? {
        SafeURLHelper.chooseImage(from: [img1v1Url, picUrl])
    }
}

nonisolated struct APIAlbumBrief: Codable, Identifiable, Hashable, Sendable {
    let id: Int?
    let name: String?
    let picUrl: String?

    var coverUrl: String? {
        picUrl?.httpsURL
    }
}

// MARK: - Search

nonisolated struct SearchResponse: Codable, Sendable {
    let result: SearchResult?
    let code: Int?
}

nonisolated struct SearchResult: Codable, Sendable {
    let songs: [APISong]?
    let songCount: Int?
}

// MARK: - Song URL

nonisolated struct SongURLResponse: Codable, Sendable {
    let data: [SongURLData]?
    let code: Int?
}

nonisolated struct SongURLData: Codable, Sendable {
    let id: Int
    let url: String?
    let bitrate: Int?
    let size: Int?
    let type: String?

    enum CodingKeys: String, CodingKey {
        case id, url
        case bitrate = "br"
        case size, type
    }
}

// MARK: - Song Detail

nonisolated struct SongDetailResponse: Codable, Sendable {
    let songs: [APISong]?
    let code: Int?
}

// MARK: - Lyrics

nonisolated struct LyricResponse: Codable, Sendable {
    let lrc: LyricContent?
    let tlyric: LyricContent?
    let klyric: LyricContent?
    let yrc: LyricContent?
    let code: Int?
}

nonisolated struct LyricContent: Codable, Sendable {
    let lyric: String?
}

// MARK: - Parsed Lyric Word & Line

struct LyricWord: Identifiable, Equatable {
    let id = UUID()
    let time: TimeInterval      // 绝对开始时间 (秒)
    let duration: TimeInterval  // 持续时长 (秒)
    let text: String            // 单字/词文本
}

struct LyricLine: Identifiable, Equatable {
    let id = UUID()
    let time: TimeInterval
    let text: String
    var translation: String?
    var duration: TimeInterval = 0
    var words: [LyricWord] = []

    var isWordSynced: Bool {
        !words.isEmpty
    }

    /// 根据当前播放时间计算精准高亮进度 (0.0 ~ 1.0)
    func progress(at currentTime: TimeInterval) -> Double {
        if isWordSynced {
            guard !words.isEmpty else { return 0 }
            let lineStart = words.first?.time ?? time
            let lineEnd = (words.last?.time ?? time) + (words.last?.duration ?? duration)

            if currentTime < lineStart { return 0.0 }
            if currentTime >= lineEnd { return 1.0 }

            var completedUnits: Double = 0
            var totalUnits: Double = 0

            for word in words {
                let units = max(1.0, Double(word.text.count))
                totalUnits += units

                if currentTime <= word.time {
                    // 尚未唱到
                } else if currentTime >= word.time + word.duration {
                    // 该字已经唱完
                    completedUnits += units
                } else {
                    // 正在唱
                    let progress = (currentTime - word.time) / max(0.01, word.duration)
                    completedUnits += units * min(1.0, max(0.0, progress))
                }
            }

            return totalUnits > 0 ? min(1.0, max(0.0, completedUnits / totalUnits)) : 0.0
        } else {
            // 普通 LRC 智能演唱时长估算
            let lineStart = time
            let lineDur = max(0.8, duration > 0 ? duration : 3.5)
            if currentTime < lineStart { return 0.0 }
            if currentTime >= lineStart + lineDur { return 1.0 }
            return min(1.0, max(0.0, (currentTime - lineStart) / lineDur))
        }
    }
}
