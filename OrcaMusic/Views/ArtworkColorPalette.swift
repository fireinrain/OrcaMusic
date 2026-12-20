//
//  ArtworkColorPalette.swift
//  OrcaMusic
//
//  Created by go love on 11/12/26.
//

import SwiftUI
import AppKit

// MARK: - 封面多维自适应调色板模型

struct ArtworkColorPalette: Equatable {
    let primary: NSColor
    let secondary: NSColor
    let accent: NSColor
    let ambient: NSColor
    let baseBackground: NSColor

    var colors: [NSColor] {
        [primary, secondary, accent, ambient]
    }
}

// MARK: - 封面多维自适应调色板提取器 (零 NSColor 采样分配 + 标量 RGB->HSB + 无排序双遍精选)

final class ArtworkColorExtractor: @unchecked Sendable {
    static let shared = ArtworkColorExtractor()

    private let cache = NSCache<NSString, PaletteBox>()
    private static let sharedColorSpace = CGColorSpaceCreateDeviceRGB()
    private static let sharedDefaultPalette = ArtworkColorPalette(
        primary: NSColor(srgbRed: 0.38, green: 0.46, blue: 0.75, alpha: 1.0),
        secondary: NSColor(srgbRed: 0.54, green: 0.36, blue: 0.70, alpha: 1.0),
        accent: NSColor(srgbRed: 0.28, green: 0.58, blue: 0.68, alpha: 1.0),
        ambient: NSColor(srgbRed: 0.44, green: 0.38, blue: 0.62, alpha: 1.0),
        baseBackground: NSColor(srgbRed: 0.04, green: 0.05, blue: 0.08, alpha: 1.0)
    )
    private static let sharedBaseBg = NSColor(srgbRed: 0.04, green: 0.05, blue: 0.08, alpha: 1.0)

    private final class PaletteBox {
        let palette: ArtworkColorPalette
        init(_ palette: ArtworkColorPalette) { self.palette = palette }
    }

    private init() {
        cache.countLimit = 100
    }

    /// 从封面位图提取自适应流光调色板（nil 封面不污染缓存，待真实封面到达后可立即提取）
    func extractPalette(from image: NSImage?, forSongId songId: Int) -> ArtworkColorPalette {
        let key = "\(songId)" as NSString
        if let cached = cache.object(forKey: key)?.palette {
            return cached
        }

        guard let image,
              let cgImage = image.cgImage(forProposedRect: nil, context: nil, hints: nil) else {
            return defaultPalette()
        }

        let palette = extractFromCGImage(cgImage)
        cache.setObject(PaletteBox(palette), forKey: key)
        return palette
    }

    private struct ScalarSample {
        let hue: Float
        let saturation: Float
        let brightness: Float
        let score: Float
    }

    private func extractFromCGImage(_ cgImage: CGImage) -> ArtworkColorPalette {
        let width = 24
        let height = 24
        let pixelCount = width * height
        var rawData = [UInt8](repeating: 0, count: pixelCount * 4)

        guard let context = CGContext(
            data: &rawData,
            width: width,
            height: height,
            bitsPerComponent: 8,
            bytesPerRow: width * 4,
            space: Self.sharedColorSpace,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue | CGBitmapInfo.byteOrder32Big.rawValue
        ) else {
            return defaultPalette()
        }

        context.interpolationQuality = .low
        context.draw(cgImage, in: CGRect(x: 0, y: 0, width: width, height: height))

        // Pass 1: 标量 RGB->HSB 直接求最高分主色，同时仅收集 saturation >= 0.22 的候选（零 NSColor 分配、零排序）
        let inv255: Float = 1.0 / 255.0
        var maxSat: Float = 0
        var bestFirst = ScalarSample(hue: 0, saturation: 0, brightness: 0, score: -1)
        var candidates: [ScalarSample] = []
        candidates.reserveCapacity(pixelCount)

        rawData.withUnsafeBufferPointer { buf in
            let ptr = buf.baseAddress!
            var offset = 0
            let totalBytes = pixelCount * 4
            while offset < totalBytes {
                let alphaByte = ptr[offset + 3]
                if alphaByte >= 128 {
                    let r = Float(ptr[offset]) * inv255
                    let g = Float(ptr[offset + 1]) * inv255
                    let b = Float(ptr[offset + 2]) * inv255

                    let maxC = max(r, max(g, b))
                    let minC = min(r, min(g, b))
                    let delta = maxC - minC
                    let bri = maxC
                    let sat: Float = maxC > 0 ? (delta / maxC) : 0

                    if sat > maxSat { maxSat = sat }

                    if !(bri < 0.12 || (sat < 0.10 && (bri < 0.20 || bri > 0.94))) {
                        var hue: Float = 0
                        if delta > 0 {
                            if maxC == r {
                                hue = ((g - b) / delta).truncatingRemainder(dividingBy: 6.0)
                                if hue < 0 { hue += 6.0 }
                            } else if maxC == g {
                                hue = ((b - r) / delta) + 2.0
                            } else {
                                hue = ((r - g) / delta) + 4.0
                            }
                            hue /= 6.0
                        }
                        let score = sat * 0.70 + bri * 0.30
                        let sample = ScalarSample(hue: hue, saturation: sat, brightness: bri, score: score)
                        if score > bestFirst.score {
                            bestFirst = sample
                        }
                        if sat >= 0.22 {
                            candidates.append(sample)
                        }
                    }
                }
                offset += 4
            }
        }

        guard maxSat >= 0.15, bestFirst.score >= 0 else {
            return defaultPalette()
        }

        // Pass 2: O(k) 寻找与主色色相差 >= 0.15 的最高分副色
        var secondary: ScalarSample?
        var bestSecScore: Float = -1
        for sample in candidates where sample.score > bestSecScore {
            let diff = abs(sample.hue - bestFirst.hue)
            if min(diff, 1.0 - diff) >= 0.15 {
                bestSecScore = sample.score
                secondary = sample
            }
        }

        // Pass 3: O(k) 寻找与主色及副色色相差均 >= 0.12 的最高分对比色
        var accent: ScalarSample?
        if let sec = secondary {
            var bestAccScore: Float = -1
            for sample in candidates where sample.score > bestAccScore {
                let d1 = abs(sample.hue - bestFirst.hue)
                let d2 = abs(sample.hue - sec.hue)
                if min(d1, 1.0 - d1) >= 0.12 && min(d2, 1.0 - d2) >= 0.12 {
                    bestAccScore = sample.score
                    accent = sample
                }
            }
        }

        return buildPalette(from: bestFirst, secondary: secondary, accent: accent)
    }

    private func buildPalette(
        from first: ScalarSample,
        secondary: ScalarSample?,
        accent: ScalarSample?
    ) -> ArtworkColorPalette {
        let isWarmEarthTone = (first.hue >= 0.03 && first.hue <= 0.15)
        let primaryVibrant: NSColor
        let secondaryVibrant: NSColor
        let accentVibrant: NSColor
        let ambientVibrant: NSColor

        if isWarmEarthTone && secondary == nil {
            primaryVibrant = NSColor(hue: 0.02, saturation: 0.88, brightness: 0.82, alpha: 1.0)
            secondaryVibrant = NSColor(hue: 0.66, saturation: 0.78, brightness: 0.72, alpha: 1.0)
            accentVibrant = NSColor(hue: 0.82, saturation: 0.82, brightness: 0.76, alpha: 1.0)
            ambientVibrant = NSColor(hue: 0.52, saturation: 0.74, brightness: 0.60, alpha: 1.0)
        } else {
            primaryVibrant = makeVibrantColor(first)
            if let sec = secondary {
                secondaryVibrant = makeVibrantColor(sec)
            } else {
                let secHue = CGFloat((first.hue + 0.55).truncatingRemainder(dividingBy: 1.0))
                secondaryVibrant = NSColor(hue: secHue, saturation: 0.78, brightness: 0.70, alpha: 1.0)
            }
            if let acc = accent {
                accentVibrant = makeVibrantColor(acc)
            } else {
                let accHue = CGFloat((first.hue + 0.78).truncatingRemainder(dividingBy: 1.0))
                accentVibrant = NSColor(hue: accHue, saturation: 0.82, brightness: 0.76, alpha: 1.0)
            }
            let ambHue = CGFloat((first.hue + 0.35).truncatingRemainder(dividingBy: 1.0))
            ambientVibrant = NSColor(hue: ambHue, saturation: 0.72, brightness: 0.56, alpha: 1.0)
        }

        return ArtworkColorPalette(
            primary: primaryVibrant,
            secondary: secondaryVibrant,
            accent: accentVibrant,
            ambient: ambientVibrant,
            baseBackground: Self.sharedBaseBg
        )
    }

    private func makeVibrantColor(_ s: ScalarSample) -> NSColor {
        let boostedSat = max(0.75, min(0.98, CGFloat(s.saturation) * 1.35))
        let boostedBri = max(0.60, min(0.85, CGFloat(s.brightness) * 1.25))
        return NSColor(hue: CGFloat(s.hue), saturation: boostedSat, brightness: boostedBri, alpha: 1.0)
    }

    func defaultPalette() -> ArtworkColorPalette {
        Self.sharedDefaultPalette
    }
}
