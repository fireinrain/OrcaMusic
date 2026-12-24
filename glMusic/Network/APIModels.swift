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
    var hiResTier: APIQualityTier?       // hr: Hi-Res
    var losslessTier: APIQualityTier?    // sq: 无损
    var highTier: APIQualityTier?        // h: 极高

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
        case hiResTier = "hr"
        case losslessTier = "sq"
        case highTier = "h"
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
        hiResTier = try container.decodeIfPresent(APIQualityTier.self, forKey: .hiResTier)
        losslessTier = try container.decodeIfPresent(APIQualityTier.self, forKey: .losslessTier)
        highTier = try container.decodeIfPresent(APIQualityTier.self, forKey: .highTier)
    }

    func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(id, forKey: .id)
        try container.encode(name, forKey: .name)
        try container.encodeIfPresent(artists, forKey: .arKey)
        try container.encodeIfPresent(album, forKey: .alKey)
        try container.encodeIfPresent(duration, forKey: .dtKey)
        try container.encodeIfPresent(hiResTier, forKey: .hiResTier)
        try container.encodeIfPresent(losslessTier, forKey: .losslessTier)
        try container.encodeIfPresent(highTier, forKey: .highTier)
    }

    var displayArtist: String {
        guard let artists, !artists.isEmpty else { return "未知艺人" }
        if artists.count == 1 {
            if let name = artists[0].name, !name.isEmpty, name.contains(where: { !$0.isWhitespace }) {
                return name
            }
            return "未知艺人"
        }
        let names = artists.compactMap { artist -> String? in
            guard let name = artist.name, !name.isEmpty, name.contains(where: { !$0.isWhitespace }) else { return nil }
            return name
        }
        return names.isEmpty ? "未知艺人" : names.joined(separator: " / ")
    }
    var displayAlbum: String { album?.name ?? "" }
    /// 最高可用音质标签：Hi-Res > 无损 > 320K，数据缺失时不显示
    var qualityLabel: String? {
        if hiResTier != nil { return "Hi-Res" }
        if losslessTier != nil { return "无损" }
        if let br = highTier?.br, br >= 320_000 { return "320K" }
        return nil
    }
    var coverUrl: String? { album?.picUrl?.httpsURL }
    var durationMs: Int { duration ?? 0 }

    var durationText: String {
        let totalSeconds = max(0, durationMs / 1000)
        let m = totalSeconds / 60
        let s = totalSeconds % 60
        return s < 10 ? "\(m):0\(s)" : "\(m):\(s)"
    }

    func hash(into hasher: inout Hasher) { hasher.combine(id) }
    static func == (lhs: APISong, rhs: APISong) -> Bool { lhs.id == rhs.id }
}

nonisolated struct APIQualityTier: Codable, Hashable, Sendable {
    let br: Int?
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

nonisolated struct LyricWord: Identifiable, Equatable, Sendable {
    let id = UUID()
    let time: TimeInterval      // 绝对开始时间 (秒)
    let duration: TimeInterval  // 持续时长 (秒)
    let text: String            // 单字/词文本
}

nonisolated struct LyricLine: Identifiable, Equatable, Sendable {
    let id = UUID()
    let time: TimeInterval
    let text: String
    var translation: String?
    var duration: TimeInterval
    let words: [LyricWord]
    /// 预计算每词累计字符权重前缀和（长度 = words.count + 1），使 30Hz 逐字进度计算降为 O(log w) 零分配
    private let wordPrefixUnits: [Double]
    private let totalWordUnits: Double
    private let wordLineStart: TimeInterval
    private let wordLineEnd: TimeInterval

    init(
        time: TimeInterval,
        text: String,
        translation: String? = nil,
        duration: TimeInterval = 0,
        words: [LyricWord] = []
    ) {
        self.time = time
        self.text = text
        self.translation = translation
        self.duration = duration
        self.words = words
        if words.isEmpty {
            self.wordPrefixUnits = []
            self.totalWordUnits = 0
            self.wordLineStart = time
            self.wordLineEnd = time + duration
        } else {
            var prefixes: [Double] = []
            prefixes.reserveCapacity(words.count + 1)
            prefixes.append(0)
            var sum: Double = 0
            for word in words {
                sum += max(1.0, Double(word.text.count))
                prefixes.append(sum)
            }
            self.wordPrefixUnits = prefixes
            self.totalWordUnits = sum
            self.wordLineStart = words[0].time
            let last = words[words.count - 1]
            self.wordLineEnd = last.time + last.duration
        }
    }

    var isWordSynced: Bool {
        !words.isEmpty
    }

    /// 根据当前播放时间计算精准高亮进度 (0.0 ~ 1.0)，逐字歌词采用 O(log w) 二分查找 + 预计算权重前缀和
    func progress(at currentTime: TimeInterval) -> Double {
        if !words.isEmpty {
            if currentTime < wordLineStart { return 0.0 }
            if currentTime >= wordLineEnd { return 1.0 }
            guard totalWordUnits > 0 else { return 0.0 }

            // 二分查找最后一个 start <= currentTime 的词
            var lo = 0
            var hi = words.count - 1
            while lo < hi {
                let mid = (lo + hi + 1) >> 1
                if words[mid].time <= currentTime {
                    lo = mid
                } else {
                    hi = mid - 1
                }
            }

            let word = words[lo]
            let prevUnits = wordPrefixUnits[lo]
            let wordUnits = wordPrefixUnits[lo + 1] - prevUnits
            let completedUnits: Double
            if currentTime <= word.time {
                completedUnits = prevUnits
            } else if currentTime >= word.time + word.duration {
                completedUnits = prevUnits + wordUnits
            } else {
                let frac = (currentTime - word.time) / max(0.01, word.duration)
                completedUnits = prevUnits + wordUnits * min(1.0, max(0.0, frac))
            }
            return min(1.0, max(0.0, completedUnits / totalWordUnits))
        } else {
            // 行级歌词（无逐字数据）：整行高亮，不按行时长线性模拟逐字扫光，
            // 估算进度与实际演唱对不上（与 iOS 版同一规则）
            return currentTime >= time ? 1.0 : 0.0
        }
    }
}
