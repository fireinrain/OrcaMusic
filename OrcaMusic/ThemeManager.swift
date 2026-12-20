//
//  ThemeManager.swift
//  OrcaMusic
//
//  Created by go love on 11/3/26.
//

import SwiftUI

/// 清新配色主题定义
enum AppTheme: String, CaseIterable, Identifiable {
    case sakura = "樱花柔粉"
    case mint = "薄荷清风"
    case ocean = "海风清蓝"
    case matcha = "抹茶初夏"
    case peach = "蜜桃日落"
    case lavender = "薰衣草紫"

    var id: String { rawValue }
    var localizedName: String { rawValue.localized }

    var englishName: String {
        switch self {
        case .sakura:   return "Sakura Pink"
        case .mint:     return "Mint Breeze"
        case .ocean:    return "Sea Breeze"
        case .matcha:   return "Matcha Green"
        case .peach:    return "Peach Sunset"
        case .lavender: return "Lavender Mist"
        }
    }

    var primaryColor: Color {
        switch self {
        case .sakura:   return Color(red: 0.96, green: 0.25, blue: 0.37)
        case .mint:     return Color(red: 0.06, green: 0.73, blue: 0.51)
        case .ocean:    return Color(red: 0.05, green: 0.65, blue: 0.91)
        case .matcha:   return Color(red: 0.09, green: 0.64, blue: 0.29)
        case .peach:    return Color(red: 0.98, green: 0.45, blue: 0.09)
        case .lavender: return Color(red: 0.55, green: 0.36, blue: 0.96)
        }
    }

    var secondaryColor: Color {
        switch self {
        case .sakura:   return Color(red: 0.99, green: 0.45, blue: 0.55)
        case .mint:     return Color(red: 0.02, green: 0.71, blue: 0.83)
        case .ocean:    return Color(red: 0.23, green: 0.51, blue: 0.96)
        case .matcha:   return Color(red: 0.52, green: 0.80, blue: 0.09)
        case .peach:    return Color(red: 0.99, green: 0.58, blue: 0.25)
        case .lavender: return Color(red: 0.68, green: 0.38, blue: 0.98)
        }
    }

    var tintColor: Color { primaryColor.opacity(0.12) }
    var gradientColors: [Color] { [primaryColor, secondaryColor] }

    var highlightColor: Color {
        switch self {
        case .sakura:   return Color(red: 1.0, green: 0.88, blue: 0.92)
        case .mint:     return Color(red: 0.70, green: 1.0, blue: 0.92)
        case .ocean:    return Color(red: 0.76, green: 0.94, blue: 1.0)
        case .matcha:   return Color(red: 0.92, green: 0.98, blue: 0.72)
        case .peach:    return Color(red: 1.0, green: 0.92, blue: 0.78)
        case .lavender: return Color(red: 0.93, green: 0.86, blue: 1.0)
        }
    }

    var lyricSoftColors: (primary: Color, secondary: Color) {
        switch self {
        case .sakura:   return (Color(red: 0.98, green: 0.70, blue: 0.75), Color(red: 0.99, green: 0.78, blue: 0.82))
        case .mint:     return (Color(red: 0.62, green: 0.89, blue: 0.80), Color(red: 0.61, green: 0.88, blue: 0.93))
        case .ocean:    return (Color(red: 0.62, green: 0.86, blue: 0.96), Color(red: 0.69, green: 0.80, blue: 0.98))
        case .matcha:   return (Color(red: 0.64, green: 0.86, blue: 0.72), Color(red: 0.81, green: 0.92, blue: 0.64))
        case .peach:    return (Color(red: 0.99, green: 0.78, blue: 0.64), Color(red: 0.99, green: 0.83, blue: 0.70))
        case .lavender: return (Color(red: 0.82, green: 0.74, blue: 0.98), Color(red: 0.87, green: 0.75, blue: 0.99))
        }
    }

    fileprivate var lyricSoftGradient: LinearGradient {
        let soft = lyricSoftColors
        return LinearGradient(
            stops: [
                .init(color: .white, location: 0.0),
                .init(color: .white.opacity(0.96), location: 0.35),
                .init(color: soft.primary, location: 0.75),
                .init(color: soft.secondary, location: 1.0)
            ],
            startPoint: .top,
            endPoint: .bottom
        )
    }
}

/// 主题状态管理器（缓存衍生渐变，避免 30Hz 歌词渲染期间反复重建 LinearGradient）
@MainActor
@Observable
final class ThemeManager {
    static let shared = ThemeManager()

    var currentTheme: AppTheme {
        didSet {
            UserDefaults.standard.set(currentTheme.rawValue, forKey: "OrcaMusic_app_theme")
            cachedLyricSoftGradient = currentTheme.lyricSoftGradient
        }
    }

    @ObservationIgnored private var cachedLyricSoftGradient: LinearGradient

    var accentColor: Color { currentTheme.primaryColor }
    var tintColor: Color { currentTheme.tintColor }
    var gradient: [Color] { currentTheme.gradientColors }
    var secondaryColor: Color { currentTheme.secondaryColor }
    var highlightColor: Color { currentTheme.highlightColor }
    var lyricSoftGradient: LinearGradient { cachedLyricSoftGradient }

    init() {
        let saved = UserDefaults.standard.string(forKey: "OrcaMusic_app_theme") ?? ""
        let initial = AppTheme(rawValue: saved) ?? .sakura
        self.currentTheme = initial
        self.cachedLyricSoftGradient = initial.lyricSoftGradient
    }

    func select(_ theme: AppTheme) {
        withAnimation(.easeInOut(duration: 0.22)) {
            currentTheme = theme
        }
    }
}
