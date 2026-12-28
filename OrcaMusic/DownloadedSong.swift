//
//  DownloadedSong.swift
//  OrcaMusic
//
//  Created by go love on 10/29/26.
//

import Foundation

// MARK: - Downloaded Song Model

struct DownloadedSong: Codable, Identifiable, Hashable, Sendable {
    let id: Int
    let name: String
    let artist: String
    let album: String
    let coverUrl: String?
    let durationMs: Int
    let fileName: String
    let localCoverName: String?
    let localLyricName: String?
    var fileSize: Int64
    let downloadedAt: Date
    var isLocalImport: Bool? = false
    var artistId: Int? = nil
    var albumId: Int? = nil

    var isLocal: Bool {
        isLocalImport == true || id < 0
    }

    var durationText: String {
        let totalSeconds = max(0, durationMs / 1000)
        let m = totalSeconds / 60
        let s = totalSeconds % 60
        return s < 10 ? "\(m):0\(s)" : "\(m):\(s)"
    }

    /// 按文件格式与平均码率推导音质标签，和在线歌曲同口径
    var qualityLabel: String? {
        let ext = (fileName as NSString).pathExtension.lowercased()
        if ["flac", "alac", "wav", "aiff", "aif"].contains(ext) { return "无损" }
        guard durationMs > 0, fileSize > 0 else { return nil }
        let kbps = Double(fileSize) * 8 / (Double(durationMs) / 1000) / 1000
        if kbps >= 300 { return "320K" }
        if kbps >= 180 { return "192K" }
        if kbps >= 110 { return "128K" }
        return nil
    }

    var fileSizeText: String {
        ByteCountFormatter.string(fromByteCount: fileSize, countStyle: .file)
    }

    var asAPISong: APISong {
        APISong(
            id: id,
            name: name,
            artists: [APIArtistBrief(id: artistId ?? 0, name: artist, picUrl: nil)],
            album: APIAlbumBrief(id: albumId ?? 0, name: album, picUrl: coverUrl),
            duration: durationMs
        )
    }

    func hash(into hasher: inout Hasher) { hasher.combine(id) }
    static func == (lhs: DownloadedSong, rhs: DownloadedSong) -> Bool { lhs.id == rhs.id }
}
