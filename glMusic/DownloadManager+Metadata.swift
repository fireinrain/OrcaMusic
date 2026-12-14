import Foundation
import AVFoundation

// MARK: - DownloadManager Audio Metadata Extraction Extension

nonisolated struct LocalAudioMetadata: Sendable {
    var title: String
    var artist: String
    var album: String
    var durationMs: Int
    var artworkData: Data?
    var lyricText: String?
}

extension DownloadManager {
    private nonisolated struct ParsedTags {
        var title: String?
        var artist: String?
        var album: String?
        var artwork: Data?
        var lyric: String?
    }

    private nonisolated static let gbkEncoding = String.Encoding(
        rawValue: CFStringConvertEncodingToNSStringEncoding(
            CFStringEncoding(CFStringEncodings.GB_18030_2000.rawValue)
        )
    )

    /// 提取音频文件的元数据、时长、封面与伴生歌词（完全在后台非主线程执行）
    nonisolated func extractMetadata(from fileURL: URL) async -> LocalAudioMetadata {
        let asset = AVURLAsset(url: fileURL)
        let filename = fileURL.deletingPathExtension().lastPathComponent

        let durationMs = await extractDuration(from: asset)
        var tags = await extractCommonMetadata(from: asset)
        await fillMissingFormatMetadata(from: asset, into: &tags)

        let lyricText = tags.lyric ?? loadCompanionLyrics(for: fileURL)
        let resolved = resolveSongInfo(filename: filename, title: tags.title, artist: tags.artist, album: tags.album)

        return LocalAudioMetadata(
            title: resolved.title,
            artist: resolved.artist,
            album: resolved.album,
            durationMs: durationMs,
            artworkData: tags.artwork,
            lyricText: lyricText
        )
    }

    private nonisolated func extractDuration(from asset: AVURLAsset) async -> Int {
        guard let duration = try? await asset.load(.duration) else { return 0 }
        let seconds = CMTimeGetSeconds(duration)
        return (seconds.isFinite && seconds > 0) ? Int(seconds * 1000) : 0
    }

    private nonisolated func extractCommonMetadata(from asset: AVURLAsset) async -> ParsedTags {
        var tags = ParsedTags()
        guard let common = try? await asset.load(.commonMetadata) else { return tags }

        for item in common {
            guard let key = item.commonKey?.rawValue else { continue }
            switch key {
            case "title":
                tags.title = await trimmedString(from: item) ?? tags.title
            case "artist":
                tags.artist = await trimmedString(from: item) ?? tags.artist
            case "albumName":
                tags.album = await trimmedString(from: item) ?? tags.album
            case "artwork":
                if let data = try? await item.load(.dataValue) { tags.artwork = data }
            default:
                break
            }
        }
        return tags
    }

    private nonisolated func fillMissingFormatMetadata(from asset: AVURLAsset, into tags: inout ParsedTags) async {
        guard let formats = try? await asset.load(.availableMetadataFormats) else { return }

        for format in formats {
            guard let items = try? await asset.loadMetadata(for: format) else { continue }
            for item in items {
                if tags.title == nil && (item.identifier == .id3MetadataTitleDescription || item.identifier == .iTunesMetadataSongName) {
                    tags.title = await trimmedString(from: item)
                } else if tags.artist == nil && (item.identifier == .id3MetadataLeadPerformer || item.identifier == .iTunesMetadataArtist) {
                    tags.artist = await trimmedString(from: item)
                } else if tags.album == nil && (item.identifier == .id3MetadataAlbumTitle || item.identifier == .iTunesMetadataAlbum) {
                    tags.album = await trimmedString(from: item)
                } else if tags.artwork == nil && (item.identifier == .id3MetadataAttachedPicture || item.identifier == .iTunesMetadataCoverArt) {
                    tags.artwork = try? await item.load(.dataValue)
                } else if tags.lyric == nil && (item.identifier == .id3MetadataUnsynchronizedLyric || item.commonKey?.rawValue == "lyrics") {
                    tags.lyric = try? await item.load(.stringValue)
                }
            }
        }
    }

    private nonisolated func trimmedString(from item: AVMetadataItem) async -> String? {
        guard let raw = try? await item.load(.stringValue) else { return nil }
        let trimmed = raw.trimmingCharacters(in: .whitespaces)
        return trimmed.isEmpty ? nil : trimmed
    }

    private nonisolated func loadCompanionLyrics(for fileURL: URL) -> String? {
        let base = fileURL.deletingPathExtension()
        let encodings: [String.Encoding] = [.utf8, .unicode, Self.gbkEncoding]
        for ext in ["lrc", "LRC"] {
            let candidate = base.appendingPathExtension(ext)
            guard let data = try? Data(contentsOf: candidate), !data.isEmpty else { continue }
            for encoding in encodings {
                if let text = String(data: data, encoding: encoding), !text.isEmpty {
                    return text
                }
            }
        }
        return nil
    }

    private nonisolated func resolveSongInfo(
        filename: String,
        title: String?,
        artist: String?,
        album: String?
    ) -> (title: String, artist: String, album: String) {
        var finalTitle = title ?? ""
        var finalArtist = artist ?? ""
        let finalAlbum = (album?.isEmpty ?? true) ? "本地音乐" : album!

        if finalTitle.isEmpty {
            if let range = filename.range(of: " - ") {
                if finalArtist.isEmpty {
                    finalArtist = String(filename[..<range.lowerBound]).trimmingCharacters(in: .whitespaces)
                }
                finalTitle = String(filename[range.upperBound...]).trimmingCharacters(in: .whitespaces)
            } else {
                finalTitle = filename
            }
        }

        finalTitle = stripLeadingTrackNumber(finalTitle)
        if finalArtist.isEmpty { finalArtist = "未知艺人" }
        return (finalTitle, finalArtist, finalAlbum)
    }

    private nonisolated func stripLeadingTrackNumber(_ title: String) -> String {
        var idx = title.startIndex
        var digitCount = 0
        while idx < title.endIndex, title[idx].isASCII, title[idx].isNumber, digitCount < 3 {
            idx = title.index(after: idx)
            digitCount += 1
        }
        guard digitCount > 0, idx < title.endIndex else { return title }
        let sepStart = idx
        while idx < title.endIndex, title[idx] == "." || title[idx] == "-" || title[idx] == " " {
            idx = title.index(after: idx)
        }
        guard idx > sepStart, idx < title.endIndex else { return title }
        return String(title[idx...]).trimmingCharacters(in: .whitespaces)
    }
}
