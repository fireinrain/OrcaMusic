import Foundation

// MARK: - Personal FM (私人 FM)

struct PersonalFmResponse: Codable, Sendable {
    let code: Int?
    let data: [APISong]?
    let popAdjust: Bool?
}

// MARK: - Similar Songs & Intelligence Roaming (相似歌曲与心动模式)

struct SimiSongResponse: Codable, Sendable {
    let code: Int?
    let songs: [APISong]?
}

struct IntelligenceSongWrapper: Codable, Sendable {
    let id: Int?
    let recommended: Bool?
    let songInfo: APISong?
    let song: APISong?

    var resolvedSong: APISong? {
        songInfo ?? song
    }
}

struct IntelligenceListResponse: Codable, Sendable {
    let code: Int?
    let message: String?
    let data: [IntelligenceSongWrapper]?
}

// MARK: - Hot Search

struct HotSearchResponse: Codable, Sendable {
    let data: [HotSearchItem]?
    let code: Int?
}

struct HotSearchItem: Codable, Identifiable, Sendable {
    let searchWord: String
    let score: Int?
    let content: String?
    var id: String { searchWord }
}

// MARK: - Toplist

struct ToplistResponse: Codable, Sendable {
    let list: [APIPlaylist]?
    let code: Int?
}

// MARK: - User Playlist

struct UserPlaylistResponse: Codable, Sendable {
    let playlist: [APIPlaylist]?
    let code: Int?
}


// MARK: - QR Login

struct QRCheckResponse: Codable, Sendable {
    let code: Int?
    let message: String?
    let cookie: String?
}

// MARK: - Login Status

struct UserProfile: Codable, Sendable {
    let userId: Int?
    let nickname: String?
    let avatarUrl: String?

    var displayAvatar: String? {
        avatarUrl?.httpsURL
    }
}
