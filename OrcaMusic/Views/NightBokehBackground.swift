//
//  NightBokehBackground.swift
//  OrcaMusic
//
//  Created by go love on 11/4/26.
//

import SwiftUI

/// 城市夜景散景光斑（直接由原生 GPU RadialGradient 着色，移除常驻 16~32MB 离屏 .drawingGroup() 纹理）
struct NightBokehBackground: View {
    @Environment(ThemeManager.self) private var themeManager

    private struct BokehSpot: Identifiable {
        let id: Int
        let xRatio: CGFloat
        let yRatio: CGFloat
        let diameter: CGFloat
        let baseOpacity: Double
        let usesSecondary: Bool
    }

    private static let spots: [BokehSpot] = [
        BokehSpot(id: 1, xRatio: 0.82, yRatio: 0.15, diameter: 290, baseOpacity: 0.12, usesSecondary: false),
        BokehSpot(id: 2, xRatio: 0.15, yRatio: 0.20, diameter: 230, baseOpacity: 0.10, usesSecondary: true),
        BokehSpot(id: 3, xRatio: 0.50, yRatio: 0.70, diameter: 260, baseOpacity: 0.09, usesSecondary: false),
        BokehSpot(id: 4, xRatio: 0.88, yRatio: 0.82, diameter: 250, baseOpacity: 0.11, usesSecondary: true),
        BokehSpot(id: 5, xRatio: 0.70, yRatio: 0.28, diameter: 130, baseOpacity: 0.15, usesSecondary: true),
        BokehSpot(id: 6, xRatio: 0.08, yRatio: 0.48, diameter: 110, baseOpacity: 0.14, usesSecondary: false),
        BokehSpot(id: 7, xRatio: 0.32, yRatio: 0.62, diameter: 120, baseOpacity: 0.13, usesSecondary: true),
        BokehSpot(id: 8, xRatio: 0.78, yRatio: 0.75, diameter: 135, baseOpacity: 0.14, usesSecondary: false)
    ]

    var body: some View {
        GeometryReader { proxy in
            let width = proxy.size.width
            let height = proxy.size.height
            let primary = themeManager.accentColor
            let secondary = themeManager.secondaryColor

            ZStack {
                primary.opacity(0.04)

                LinearGradient(
                    colors: [primary.opacity(0.08), secondary.opacity(0.04), Color.clear],
                    startPoint: .top,
                    endPoint: .center
                )

                ForEach(Self.spots) { spot in
                    let color = spot.usesSecondary ? secondary : primary
                    RadialGradient(
                        colors: [
                            color.opacity(spot.baseOpacity),
                            color.opacity(spot.baseOpacity * 0.65),
                            color.opacity(spot.baseOpacity * 0.2),
                            Color.clear
                        ],
                        center: .center,
                        startRadius: 0,
                        endRadius: spot.diameter / 2
                    )
                    .frame(width: spot.diameter, height: spot.diameter)
                    .position(x: width * spot.xRatio, y: height * spot.yRatio)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .ignoresSafeArea()
        .allowsHitTesting(false)
        .animation(.easeInOut(duration: 0.35), value: themeManager.currentTheme)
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
