//
//  NightBokehBackground.swift
//  OrcaMusic
//
//  Created by go love on 11/4/26.
//

import SwiftUI
import AppKit

/// 将散景背景离屏预渲染为单张纹理并按主题/尺寸缓存，避免 SwiftUI 每帧提交多层 RadialGradient 造成 GPU 填充率压力
private enum NightBokehRenderer {
    private struct Spot {
        let xRatio: CGFloat
        let yRatio: CGFloat
        let diameter: CGFloat
        let baseOpacity: CGFloat
        let usesSecondary: Bool
    }

    private static let spots: [Spot] = [
        Spot(xRatio: 0.82, yRatio: 0.15, diameter: 290, baseOpacity: 0.12, usesSecondary: false),
        Spot(xRatio: 0.15, yRatio: 0.20, diameter: 230, baseOpacity: 0.10, usesSecondary: true),
        Spot(xRatio: 0.50, yRatio: 0.70, diameter: 260, baseOpacity: 0.09, usesSecondary: false),
        Spot(xRatio: 0.88, yRatio: 0.82, diameter: 250, baseOpacity: 0.11, usesSecondary: true),
        Spot(xRatio: 0.70, yRatio: 0.28, diameter: 130, baseOpacity: 0.15, usesSecondary: true),
        Spot(xRatio: 0.08, yRatio: 0.48, diameter: 110, baseOpacity: 0.14, usesSecondary: false),
        Spot(xRatio: 0.32, yRatio: 0.62, diameter: 120, baseOpacity: 0.13, usesSecondary: true),
        Spot(xRatio: 0.78, yRatio: 0.75, diameter: 135, baseOpacity: 0.14, usesSecondary: false)
    ]

    private static let cache = NSCache<NSString, NSImage>()

    private static func cacheKey(theme: AppTheme, width: Int, height: Int) -> NSString {
        "\(theme.rawValue)|\(width)x\(height)" as NSString
    }

    static func cachedImage(theme: AppTheme, size: CGSize) -> NSImage? {
        let width = max(1, Int(size.width.rounded()))
        let height = max(1, Int(size.height.rounded()))
        return cache.object(forKey: cacheKey(theme: theme, width: width, height: height))
    }

    static func image(theme: AppTheme, size: CGSize) -> NSImage? {
        let width = max(1, Int(size.width.rounded()))
        let height = max(1, Int(size.height.rounded()))
        let key = cacheKey(theme: theme, width: width, height: height)
        if let hit = cache.object(forKey: key) { return hit }

        guard let colorSpace = CGColorSpace(name: CGColorSpace.sRGB),
              let context = CGContext(
                  data: nil,
                  width: width,
                  height: height,
                  bitsPerComponent: 8,
                  bytesPerRow: 0,
                  space: colorSpace,
                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
              ) else { return nil }

        let primaryNS = NSColor(theme.primaryColor).usingColorSpace(.sRGB) ?? .systemPink
        let secondaryNS = NSColor(theme.secondaryColor).usingColorSpace(.sRGB) ?? .systemTeal
        let w = CGFloat(width)
        let h = CGFloat(height)

        context.clear(CGRect(x: 0, y: 0, width: w, height: h))
        context.setFillColor(primaryNS.withAlphaComponent(0.04).cgColor)
        context.fill(CGRect(x: 0, y: 0, width: w, height: h))

        if let linear = CGGradient(
            colorsSpace: colorSpace,
            colors: [
                primaryNS.withAlphaComponent(0.08).cgColor,
                secondaryNS.withAlphaComponent(0.04).cgColor,
                primaryNS.withAlphaComponent(0).cgColor
            ] as CFArray,
            locations: [0.0, 0.5, 1.0]
        ) {
            context.drawLinearGradient(
                linear,
                start: CGPoint(x: w * 0.5, y: h),
                end: CGPoint(x: w * 0.5, y: h * 0.5),
                options: [.drawsBeforeStartLocation, .drawsAfterEndLocation]
            )
        }

        for spot in spots {
            let color = spot.usesSecondary ? secondaryNS : primaryNS
            let center = CGPoint(x: w * spot.xRatio, y: h * (1.0 - spot.yRatio))
            let radius = spot.diameter * 0.5
            let colors = [
                color.withAlphaComponent(spot.baseOpacity).cgColor,
                color.withAlphaComponent(spot.baseOpacity * 0.65).cgColor,
                color.withAlphaComponent(spot.baseOpacity * 0.2).cgColor,
                color.withAlphaComponent(0).cgColor
            ]
            guard let radial = CGGradient(
                colorsSpace: colorSpace,
                colors: colors as CFArray,
                locations: [0.0, 1.0 / 3.0, 2.0 / 3.0, 1.0]
            ) else { continue }
            context.drawRadialGradient(
                radial,
                startCenter: center,
                startRadius: 0,
                endCenter: center,
                endRadius: radius,
                options: [.drawsBeforeStartLocation, .drawsAfterEndLocation]
            )
        }

        guard let cgImage = context.makeImage() else { return nil }
        let image = NSImage(cgImage: cgImage, size: CGSize(width: width, height: height))
        cache.setObject(image, forKey: key)
        return image
    }
}

/// 城市夜景散景光斑（单纹理缓存 + 主题切换淡入，保留通透氛围同时消除多层实时渐变开销）
struct NightBokehBackground: View {
    @Environment(ThemeManager.self) private var themeManager
    @State private var renderedImage: NSImage?
    @State private var renderedTheme: AppTheme?

    private struct RenderRequest: Hashable {
        let theme: AppTheme
        let width: Int
        let height: Int
    }

    var body: some View {
        GeometryReader { proxy in
            let size = proxy.size
            let width = max(1, Int(size.width.rounded()))
            let height = max(1, Int(size.height.rounded()))
            let request = RenderRequest(theme: themeManager.currentTheme, width: width, height: height)

            ZStack {
                themeManager.accentColor.opacity(0.04)

                if let renderedImage {
                    Image(nsImage: renderedImage)
                        .resizable()
                        .interpolation(.high)
                        .frame(width: size.width, height: size.height)
                        .id(renderedTheme)
                        .transition(.opacity)
                }
            }
            .frame(width: size.width, height: size.height)
            .task(id: request) {
                let theme = themeManager.currentTheme
                let targetSize = CGSize(width: width, height: height)

                if let cached = NightBokehRenderer.cachedImage(theme: theme, size: targetSize) {
                    withAnimation(.easeInOut(duration: 0.28)) {
                        renderedImage = cached
                        renderedTheme = theme
                    }
                    return
                }

                // 窗口缩放期间合并高频重绘请求
                try? await Task.sleep(nanoseconds: 60_000_000)
                guard !Task.isCancelled else { return }

                let image = await Task.detached(priority: .utility) {
                    NightBokehRenderer.image(theme: theme, size: targetSize)
                }.value
                guard !Task.isCancelled, let image else { return }

                withAnimation(.easeInOut(duration: 0.28)) {
                    renderedImage = image
                    renderedTheme = theme
                }
            }
        }
        .ignoresSafeArea()
        .allowsHitTesting(false)
    }
}

#Preview {
    ZStack {
        Color.black
        NightBokehBackground()
    }
    .frame(width: 800, height: 600)
    .environment(ThemeManager.shared)
}
