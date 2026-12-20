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

    var isLocal: Bool {
        isLocalImport == true || id < 0
    }

    var durationText: String {
        let totalSeconds = max(0, durationMs / 1000)
        let m = totalSeconds / 60
        let s = totalSeconds % 60
        return s < 10 ? "\(m):0\(s)" : "\(m):\(s)"
    }

    var fileSizeText: String {
        ByteCountFormatter.string(fromByteCount: fileSize, countStyle: .file)
    }

    var asAPISong: APISong {
        APISong(
            id: id,
            name: name,
            artists: [APIArtistBrief(id: 0, name: artist, picUrl: nil)],
            album: APIAlbumBrief(id: 0, name: album, picUrl: coverUrl),
            duration: durationMs
        )
    }

    func hash(into hasher: inout Hasher) { hasher.combine(id) }
    static func == (lhs: DownloadedSong, rhs: DownloadedSong) -> Bool { lhs.id == rhs.id }
}
