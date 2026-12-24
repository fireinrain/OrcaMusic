//
//  ArtworkColorPalette.swift
//  glMusic
//

import SwiftUI
import AppKit

struct ArtworkColorPalette: Equatable {
    let primary: NSColor
    let secondary: NSColor
    let accent: NSColor
    let ambient: NSColor
    let baseBackground: NSColor

    var colors: [NSColor] { [primary, secondary, accent, ambient] }
}

/// 按面积取封面主色：色相直方图加权（面积 × 饱和度），颜色取该色相区像素的真实平均值。
/// 旧版挑单个最艳像素，暖色肤色总赢，每首歌都变橙红——不要退回去。
final class ArtworkColorExtractor: @unchecked Sendable {
    static let shared = ArtworkColorExtractor()

    private let cache = NSCache<NSString, PaletteBox>()
    private static let sharedColorSpace = CGColorSpaceCreateDeviceRGB()
    private static let sharedDefaultPalette = ArtworkColorPalette(
        primary: NSColor(srgbRed: 0.30, green: 0.36, blue: 0.58, alpha: 1.0),
        secondary: NSColor(srgbRed: 0.42, green: 0.30, blue: 0.55, alpha: 1.0),
        accent: NSColor(srgbRed: 0.24, green: 0.44, blue: 0.52, alpha: 1.0),
        ambient: NSColor(srgbRed: 0.16, green: 0.18, blue: 0.32, alpha: 1.0),
        baseBackground: NSColor(srgbRed: 0.04, green: 0.05, blue: 0.08, alpha: 1.0)
    )

    private final class PaletteBox {
        let palette: ArtworkColorPalette
        init(_ palette: ArtworkColorPalette) { self.palette = palette }
    }

    private init() { cache.countLimit = 100 }

    func extractPalette(from image: NSImage?, forSongId songId: Int) -> ArtworkColorPalette {
        // 缓存必须绑定封面图片本身：切歌瞬间 currentArtwork 还是上一首的，
        // 只按 songId 缓存会把旧封面颜色记成新歌的
        let key = "\(songId)-\(image.map { ObjectIdentifier($0).hashValue } ?? 0)" as NSString
        if let cached = cache.object(forKey: key)?.palette { return cached }
        guard let image,
              let cgImage = image.cgImage(forProposedRect: nil, context: nil, hints: nil) else {
            return defaultPalette()
        }
        let palette = extractFromCGImage(cgImage)
        cache.setObject(PaletteBox(palette), forKey: key)
        return palette
    }

    private struct HueBin {
        var weight: Float = 0
        var r: Float = 0
        var g: Float = 0
        var b: Float = 0
    }

    private func extractFromCGImage(_ cgImage: CGImage) -> ArtworkColorPalette {
        let size = 48
        var rawData = [UInt8](repeating: 0, count: size * size * 4)
        guard let context = CGContext(
            data: &rawData, width: size, height: size,
            bitsPerComponent: 8, bytesPerRow: size * 4,
            space: Self.sharedColorSpace,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue | CGBitmapInfo.byteOrder32Big.rawValue
        ) else { return defaultPalette() }
        context.interpolationQuality = .medium
        context.draw(cgImage, in: CGRect(x: 0, y: 0, width: size, height: size))

        let binCount = 24
        var bins = [HueBin](repeating: HueBin(), count: binCount)
        var avgR: Float = 0, avgG: Float = 0, avgB: Float = 0, avgN: Float = 0, satSum: Float = 0
        let inv255: Float = 1.0 / 255.0

        for i in stride(from: 0, to: rawData.count, by: 4) {
            guard rawData[i + 3] >= 128 else { continue }
            let r = Float(rawData[i]) * inv255
            let g = Float(rawData[i + 1]) * inv255
            let b = Float(rawData[i + 2]) * inv255
            avgR += r; avgG += g; avgB += b; avgN += 1

            let maxC = max(r, max(g, b))
            let minC = min(r, min(g, b))
            let delta = maxC - minC
            let sat: Float = maxC > 0 ? delta / maxC : 0
            satSum += sat
            // 太灰、太黑、太白的像素不参与色相竞争，但已计入整体平均色
            guard sat >= 0.28, maxC >= 0.15, maxC <= 0.96 else { continue }
            var hue: Float = 0
            if delta > 0 {
                if maxC == r {
                    hue = ((g - b) / delta).truncatingRemainder(dividingBy: 6.0)
                    if hue < 0 { hue += 6.0 }
                } else if maxC == g {
                    hue = (b - r) / delta + 2.0
                } else {
                    hue = (r - g) / delta + 4.0
                }
                hue /= 6.0
            }
            // 权重 = 面积 × 饱和度：大面积的封面底色赢，零星艳色输
            let w = sat * sat * 4
            let idx = min(binCount - 1, Int(hue * Float(binCount)))
            bins[idx].weight += w
            bins[idx].r += r * w
            bins[idx].g += g * w
            bins[idx].b += b * w
        }

        guard avgN > 0 else { return defaultPalette() }
        let average = NSColor(srgbRed: CGFloat(avgR / avgN), green: CGFloat(avgG / avgN),
                              blue: CGFloat(avgB / avgN), alpha: 1.0)

        // 平滑相邻色相区，避免主色被切分到两个桶里
        var smoothed = [Float](repeating: 0, count: binCount)
        for i in 0..<binCount {
            smoothed[i] = bins[(i + binCount - 1) % binCount].weight * 0.5
                + bins[i].weight
                + bins[(i + 1) % binCount].weight * 0.5
        }
        let ranked = (0..<binCount).sorted { smoothed[$0] > smoothed[$1] }
        // 整张封面平均饱和度很低（黑白封面）：走平均色单色系，不许暖灰冒充主色
        guard let top = ranked.first, smoothed[top] > 0, satSum / avgN >= 0.14 else {
            // 整张封面几乎无彩色：用平均色做单色系
            return ArtworkColorPalette(
                primary: toned(average, brightness: 0.42),
                secondary: average.blended(withFraction: 0.35, of: .black) ?? average,
                accent: average.blended(withFraction: 0.25, of: .white) ?? average,
                ambient: average.blended(withFraction: 0.55, of: .black) ?? average,
                baseBackground: average.blended(withFraction: 0.75, of: .black) ?? average
            )
        }

        func binColor(_ idx: Int) -> NSColor {
            // 合并相邻桶的真实像素平均
            var w: Float = 0, r: Float = 0, g: Float = 0, b: Float = 0
            for d in [-1, 0, 1] {
                let bin = bins[(idx + d + binCount) % binCount]
                w += bin.weight; r += bin.r; g += bin.g; b += bin.b
            }
            guard w > 0 else { return average }
            return NSColor(srgbRed: CGFloat(r / w), green: CGFloat(g / w),
                           blue: CGFloat(b / w), alpha: 1.0)
        }
        func hueDistance(_ a: Int, _ b: Int) -> Int {
            let d = abs(a - b)
            return min(d, binCount - d)
        }

        let primary = binColor(top)
        // 副色：色相拉开至少 3 个桶（45°）里权重最大的；没有就用主色深版
        let secondaryIdx = ranked.first { hueDistance($0, top) >= 3 && smoothed[$0] > smoothed[top] * 0.12 }
        let secondary = secondaryIdx.map(binColor) ?? (primary.blended(withFraction: 0.35, of: .black) ?? primary)
        // 点缀色：与主副都拉开的第三色；没有就用主色亮版
        let accentIdx = ranked.first {
            hueDistance($0, top) >= 3
                && (secondaryIdx == nil || hueDistance($0, secondaryIdx!) >= 3)
                && smoothed[$0] > smoothed[top] * 0.08
        }
        let accent = accentIdx.map(binColor) ?? (primary.blended(withFraction: 0.25, of: .white) ?? primary)

        // 原色直用，不调饱和度不调亮度；只有底色压暗保证歌词可读
        return ArtworkColorPalette(
            primary: toned(primary, brightness: 0.46),
            secondary: toned(secondary, brightness: 0.40),
            accent: toned(accent, brightness: 0.50),
            ambient: toned(average, brightness: 0.22),
            baseBackground: average.blended(withFraction: 0.65, of: .black) ?? average
        )
    }

    /// 保留色相，把饱和度与亮度收到目标附近，避免艳俗刺眼
    private func toned(_ color: NSColor, brightness target: CGFloat) -> NSColor {
        guard let c = color.usingColorSpace(.sRGB) else { return color }
        var h: CGFloat = 0, s: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
        c.getHue(&h, saturation: &s, brightness: &b, alpha: &a)
        let newSat = min(s, 0.68)
        let newBri = min(max(b * 0.85, target * 0.8), target * 1.25)
        return NSColor(hue: h, saturation: newSat, brightness: newBri, alpha: 1.0)
    }

    func defaultPalette() -> ArtworkColorPalette { Self.sharedDefaultPalette }
}
