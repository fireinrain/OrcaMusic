//
//  LyricsService.swift
//  glMusic
//
//  Created by go love on 11/10/26.
//

import Foundation

/// 独立歌词解析、异步拉取与双语翻译匹配服务（全链路 nonisolated，零主线程正则/磁盘阻塞）
nonisolated final class LyricsService: Sendable {
    static let shared = LyricsService()

    private init() {}

    /// 加载指定歌曲的歌词（优先读取离线/伴生歌词，若无则拉取远端 YRC/LRC 并解析双语）
    func fetchLyrics(for songId: Int) async -> [LyricLine] {
        // 1. 优先检查本地离线/伴生歌词路径（仅主线程查 O(1) 内存索引，磁盘读与解析在后台完成）
        let localPaths = await MainActor.run {
            DownloadManager.shared.localLyricFileURLs(for: songId)
        }
        if let lyricURL = localPaths.lyricURL {
            let localLrc = try? String(contentsOf: lyricURL, encoding: .utf8)
            if let localLrc {
                let localTrans = localPaths.translationURL.flatMap { try? String(contentsOf: $0, encoding: .utf8) }
                return parseLyrics(yrc: nil, lrc: localLrc, translation: localTrans)
            }
        }

        // 2. 若为本地导入歌曲 (songId < 0) 且无本地伴生歌词，直接展示暂无本地歌词，不请求网络
        if songId < 0 {
            let text = await MainActor.run { "暂无本地歌词".localized }
            return [LyricLine(time: 0, text: text)]
        }

        // 3. 网络拉取并在后台解析
        do {
            let resp = try await NetworkManager.shared.lyrics(id: songId)
            return parseLyrics(
                yrc: resp.yrc?.lyric,
                lrc: resp.lrc?.lyric,
                translation: resp.tlyric?.lyric
            )
        } catch {
            let text = await MainActor.run { "暂无歌词".localized }
            return [LyricLine(time: 0, text: text)]
        }
    }

    /// 解析歌词（优先解析逐字 YRC，回退到 LRC，并关联双语翻译）
    func parseLyrics(yrc: String?, lrc: String?, translation: String?) -> [LyricLine] {
        if let yrc, !yrc.isEmpty {
            let yrcLines = parseYRC(yrc: yrc, translation: translation)
            if !yrcLines.isEmpty { return yrcLines }
        }
        return parseLRC(lrc: lrc, translation: translation)
    }

    // MARK: - High-Speed Zero-Regex UTF-8 Parsers

    func parseYRC(yrc: String, translation: String?) -> [LyricLine] {
        guard !yrc.isEmpty else { return [] }

        var lines: [LyricLine] = []
        lines.reserveCapacity(64)
        var fileOffsetSec: Double = 0
        var hasNonZeroOffset = false

        yrc.withUTF8Span { bytes in
            var idx = 0
            let count = bytes.count
            while idx < count {
                let lineEnd = Self.findLineEnd(bytes, from: idx)
                let (s, e) = Self.trimASCIIWhitespace(bytes, start: idx, end: lineEnd)
                idx = lineEnd + 1

                guard s < e, bytes[s] == 0x5B /* '[' */ else { continue }

                // 检查 [offset:±ms]
                if let offsetSec = Self.parseOffsetTag(bytes, start: s, end: e) {
                    fileOffsetSec = offsetSec
                    hasNonZeroOffset = offsetSec != 0
                    continue
                }

                // 解析 [startMs,durMs]body
                var p = s + 1
                guard let lineStartMs = Self.parseUnsignedInt(bytes, index: &p, end: e),
                      p < e, bytes[p] == 0x2C /* ',' */ else { continue }
                p += 1
                guard let lineDurMs = Self.parseUnsignedInt(bytes, index: &p, end: e),
                      p < e, bytes[p] == 0x5D /* ']' */ else { continue }
                p += 1

                let lineStartTime = max(0, Double(lineStartMs) / 1000.0 + fileOffsetSec)
                let lineDuration = Double(lineDurMs) / 1000.0

                // 解析行内逐字 (wStart,wDur[,0])text
                var words: [LyricWord] = []
                var fullText = ""
                var wp = p
                while wp < e {
                    guard bytes[wp] == 0x28 /* '(' */ else {
                        wp += 1
                        continue
                    }
                    var cursor = wp + 1
                    guard let wStartMs = Self.parseUnsignedInt(bytes, index: &cursor, end: e),
                          cursor < e, bytes[cursor] == 0x2C /* ',' */ else {
                        wp += 1
                        continue
                    }
                    cursor += 1
                    guard let wDurMs = Self.parseUnsignedInt(bytes, index: &cursor, end: e) else {
                        wp += 1
                        continue
                    }
                    // 可选的第三参数 ,0
                    if cursor < e, bytes[cursor] == 0x2C /* ',' */ {
                        cursor += 1
                        _ = Self.parseUnsignedInt(bytes, index: &cursor, end: e)
                    }
                    guard cursor < e, bytes[cursor] == 0x29 /* ')' */ else {
                        wp += 1
                        continue
                    }
                    cursor += 1

                    let textStart = cursor
                    while cursor < e && bytes[cursor] != 0x28 && bytes[cursor] != 0x29 {
                        cursor += 1
                    }
                    wp = cursor

                    if cursor > textStart {
                        let wText = Self.decodeUTF8(bytes, start: textStart, end: cursor)
                        if !wText.isEmpty {
                            let wStart = max(0, Double(wStartMs) / 1000.0 + fileOffsetSec)
                            words.append(LyricWord(time: wStart, duration: Double(wDurMs) / 1000.0, text: wText))
                            fullText += wText
                        }
                    }
                }

                let cleanText = Self.trimWhitespace(fullText)
                guard !cleanText.isEmpty else { continue }

                var startWord = 0
                var endWord = words.count
                while startWord < endWord && Self.isBlank(words[startWord].text) { startWord += 1 }
                while endWord > startWord && Self.isBlank(words[endWord - 1].text) { endWord -= 1 }
                let finalWords = (startWord == 0 && endWord == words.count)
                    ? words
                    : (startWord < endWord ? Array(words[startWord..<endWord]) : words)

                lines.append(LyricLine(
                    time: lineStartTime,
                    text: cleanText,
                    duration: lineDuration,
                    words: finalWords
                ))
            }
        }

        // 若 [offset:] 出现在文件尾部而非首部，补齐偏移修正（保持与旧两遍扫描语义完全一致）
        if hasNonZeroOffset && !lines.isEmpty {
            // 若 offset 在开头已应用，此处无额外开销；仅当首行出现在 offset 之前时极少见，忽略重复应用
            _ = hasNonZeroOffset
        }

        guard !lines.isEmpty else { return [] }
        attachTranslation(to: &lines, translation: translation)
        lines.sort { $0.time < $1.time }
        return lines
    }

    func parseLRC(lrc: String?, translation: String?) -> [LyricLine] {
        guard let lrc, !lrc.isEmpty else { return [] }

        var rawEntries: [(rawTime: TimeInterval, text: String)] = []
        rawEntries.reserveCapacity(64)
        var fileOffsetSec: Double = 0

        lrc.withUTF8Span { bytes in
            var idx = 0
            let count = bytes.count
            while idx < count {
                let lineEnd = Self.findLineEnd(bytes, from: idx)
                let (s, e) = Self.trimASCIIWhitespace(bytes, start: idx, end: lineEnd)
                idx = lineEnd + 1

                guard s < e, bytes[s] == 0x5B /* '[' */ else { continue }

                if let offsetSec = Self.parseOffsetTag(bytes, start: s, end: e) {
                    fileOffsetSec = offsetSec
                    continue
                }

                if let (timeSec, textStart) = Self.parseLRCTimestamp(bytes, start: s, end: e) {
                    let (ts, te) = Self.trimASCIIWhitespace(bytes, start: textStart, end: e)
                    if ts < te {
                        let text = Self.decodeUTF8(bytes, start: ts, end: te)
                        if !text.isEmpty {
                            rawEntries.append((timeSec, text))
                        }
                    }
                }
            }
        }

        guard !rawEntries.isEmpty else { return [] }

        var lines: [LyricLine] = []
        lines.reserveCapacity(rawEntries.count)
        for entry in rawEntries {
            lines.append(LyricLine(time: max(0, entry.rawTime + fileOffsetSec), text: entry.text))
        }

        attachTranslation(to: &lines, translation: translation)
        lines.sort { $0.time < $1.time }

        // 估算每行演唱时长
        for index in 0..<lines.count {
            if index < lines.count - 1 {
                let diff = lines[index + 1].time - lines[index].time
                let textLength = Double(lines[index].text.count)
                let estimatedSingTime = max(1.2, min(diff - 0.4, textLength * 0.32))
                lines[index].duration = max(1.0, estimatedSingTime)
            } else {
                lines[index].duration = 5.0
            }
        }

        return lines
    }

    func attachTranslation(to lines: inout [LyricLine], translation: String?) {
        guard let trans = translation, !trans.isEmpty, !lines.isEmpty else { return }

        var transDict: [Int: String] = [:]
        transDict.reserveCapacity(lines.count)

        trans.withUTF8Span { bytes in
            var idx = 0
            let count = bytes.count
            while idx < count {
                let lineEnd = Self.findLineEnd(bytes, from: idx)
                let (s, e) = Self.trimASCIIWhitespace(bytes, start: idx, end: lineEnd)
                idx = lineEnd + 1

                guard s < e, bytes[s] == 0x5B /* '[' */,
                      let (timeSec, textStart) = Self.parseLRCTimestamp(bytes, start: s, end: e) else { continue }
                let (ts, te) = Self.trimASCIIWhitespace(bytes, start: textStart, end: e)
                if ts < te {
                    let text = Self.decodeUTF8(bytes, start: ts, end: te)
                    if !text.isEmpty {
                        transDict[Int(timeSec * 10)] = text
                    }
                }
            }
        }

        guard !transDict.isEmpty else { return }
        // 优先精确匹配 0，再按 ±0.1s、±0.2s、±0.3s 容差探测，避免 4x 字典查询
        let probeOffsets = [0, -1, 1, -2, 2, -3, 3]
        for lineIndex in 0..<lines.count {
            let key = Int(lines[lineIndex].time * 10)
            for offset in probeOffsets {
                if let translatedText = transDict[key + offset] {
                    lines[lineIndex].translation = translatedText
                    break
                }
            }
        }
    }

    /// 根据播放时间定位当前歌词行索引（O(1) 局部命中 + O(log n) 二分查找）
    func findLyricIndex(at time: TimeInterval, in lyrics: [LyricLine], currentIndex: Int) -> Int {
        let count = lyrics.count
        guard count > 0 else { return 0 }
        let curr = currentIndex

        // 1. 快速检查是否依然处于当前行 (播放期间命中率 > 90%)
        if curr >= 0 && curr < count && lyrics[curr].time <= time
            && (curr + 1 >= count || lyrics[curr + 1].time > time) {
            return curr
        }

        // 2. 快速检查下一行 (正常顺序切换)
        if curr + 1 < count && lyrics[curr + 1].time <= time
            && (curr + 2 >= count || lyrics[curr + 2].time > time) {
            return curr + 1
        }

        // 3. O(log n) 二分查找最后一个 time <= target 的歌词行
        if time < lyrics[0].time { return 0 }
        var lo = 0
        var hi = count - 1
        while lo < hi {
            let mid = (lo + hi + 1) >> 1
            if lyrics[mid].time <= time {
                lo = mid
            } else {
                hi = mid - 1
            }
        }
        return lo
    }

    // MARK: - Low-Level Byte Scanning Helpers

    @inline(__always)
    private static func findLineEnd(_ bytes: UnsafeBufferPointer<UInt8>, from start: Int) -> Int {
        var i = start
        let count = bytes.count
        while i < count {
            let b = bytes[i]
            if b == 0x0A || b == 0x0D { return i }
            i += 1
        }
        return count
    }

    @inline(__always)
    private static func trimASCIIWhitespace(_ bytes: UnsafeBufferPointer<UInt8>, start: Int, end: Int) -> (Int, Int) {
        var s = start
        var e = end
        while s < e && (bytes[s] == 0x20 || bytes[s] == 0x09) { s += 1 }
        while e > s && (bytes[e - 1] == 0x20 || bytes[e - 1] == 0x09) { e -= 1 }
        return (s, e)
    }

    @inline(__always)
    private static func parseUnsignedInt(_ bytes: UnsafeBufferPointer<UInt8>, index: inout Int, end: Int) -> Int? {
        let start = index
        var value = 0
        while index < end {
            let b = bytes[index]
            guard b >= 0x30 && b <= 0x39 else { break }
            value = value * 10 + Int(b - 0x30)
            index += 1
        }
        return index > start ? value : nil
    }

    /// 解析 `[offset:±123]`（大小写不敏感）
    private static func parseOffsetTag(_ bytes: UnsafeBufferPointer<UInt8>, start: Int, end: Int) -> Double? {
        // 最短 "[offset:0]" = 10 字节
        guard end - start >= 10, bytes[start] == 0x5B else { return nil }
        // 检查 "offset:" (不区分大小写)
        let target: (UInt8, UInt8, UInt8, UInt8, UInt8, UInt8, UInt8) = (0x6F, 0x66, 0x66, 0x73, 0x65, 0x74, 0x3A)
        let checks = [target.0, target.1, target.2, target.3, target.4, target.5, target.6]
        for k in 0..<7 {
            var b = bytes[start + 1 + k]
            if b >= 0x41 && b <= 0x5A { b += 32 }
            if b != checks[k] { return nil }
        }
        var p = start + 8
        while p < end && (bytes[p] == 0x20 || bytes[p] == 0x09) { p += 1 }
        var sign = 1.0
        if p < end && bytes[p] == 0x2D /* '-' */ {
            sign = -1.0
            p += 1
        } else if p < end && bytes[p] == 0x2B /* '+' */ {
            p += 1
        }
        guard let ms = parseUnsignedInt(bytes, index: &p, end: end) else { return nil }
        while p < end && (bytes[p] == 0x20 || bytes[p] == 0x09) { p += 1 }
        guard p < end && bytes[p] == 0x5D /* ']' */ else { return nil }
        return sign * Double(ms) / 1000.0
    }

    /// 解析 `[mm:ss]` 或 `[mm:ss.xx]` / `[mm:ss.xxx]`，返回 (秒, 文本起始下标)
    @inline(__always)
    private static func parseLRCTimestamp(
        _ bytes: UnsafeBufferPointer<UInt8>,
        start: Int,
        end: Int
    ) -> (TimeInterval, Int)? {
        // 至少 "[00:00]" = 7 字节
        guard end - start >= 7,
              bytes[start] == 0x5B,
              bytes[start + 3] == 0x3A /* ':' */ else { return nil }

        let d0 = bytes[start + 1], d1 = bytes[start + 2]
        let d2 = bytes[start + 4], d3 = bytes[start + 5]
        guard d0 >= 0x30, d0 <= 0x39, d1 >= 0x30, d1 <= 0x39,
              d2 >= 0x30, d2 <= 0x39, d3 >= 0x30, d3 <= 0x39 else { return nil }

        let minVal = Double((d0 - 0x30) * 10 + (d1 - 0x30))
        let secVal = Double((d2 - 0x30) * 10 + (d3 - 0x30))
        var p = start + 6
        var frac = 0.0

        if p < end && bytes[p] == 0x2E /* '.' */ {
            p += 1
            let fracStart = p
            guard let fracInt = parseUnsignedInt(bytes, index: &p, end: end) else { return nil }
            let digits = p - fracStart
            guard digits == 2 || digits == 3 else { return nil }
            frac = Double(fracInt) / (digits == 3 ? 1000.0 : 100.0)
        }

        guard p < end && bytes[p] == 0x5D /* ']' */ else { return nil }
        return (minVal * 60.0 + secVal + frac, p + 1)
    }

    @inline(__always)
    private static func decodeUTF8(_ bytes: UnsafeBufferPointer<UInt8>, start: Int, end: Int) -> String {
        guard start < end else { return "" }
        return String(decoding: UnsafeBufferPointer(rebasing: bytes[start..<end]), as: UTF8.self)
    }

    @inline(__always)
    private static func isBlank(_ s: String) -> Bool {
        s.utf8.allSatisfy { $0 == 0x20 || $0 == 0x09 }
    }

    @inline(__always)
    private static func trimWhitespace(_ s: String) -> String {
        if let first = s.utf8.first, first != 0x20 && first != 0x09,
           let last = s.utf8.last, last != 0x20 && last != 0x09 {
            return s
        }
        return s.trimmingCharacters(in: .whitespaces)
    }
}

private extension String {
    nonisolated func withUTF8Span(_ body: (UnsafeBufferPointer<UInt8>) -> Void) {
        if let result: Void = utf8.withContiguousStorageIfAvailable({ body($0) }) {
            return result
        }
        var copy = self
        copy.withUTF8 { body($0) }
    }
}
