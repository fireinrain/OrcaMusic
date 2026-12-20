//
//  LyricsStyleSettingsView.swift
//  OrcaMusic
//
//  Created by go love on 11/8/26.
//

import SwiftUI

/// 歌词对齐方式
enum LyricsAlignment: String, CaseIterable, Identifiable {
    case leading = "leading"
    case center = "center"

    var id: String { rawValue }

    var title: String {
        switch self {
        case .leading: return "居左".localized
        case .center: return "居中".localized
        }
    }

    var iconName: String {
        switch self {
        case .leading: return "text.alignleft"
        case .center: return "text.aligncenter"
        }
    }

    var textAlignment: TextAlignment {
        switch self {
        case .leading: return .leading
        case .center: return .center
        }
    }

    var horizontalAlignment: HorizontalAlignment {
        switch self {
        case .leading: return .leading
        case .center: return .center
        }
    }

    var frameAlignment: Alignment {
        switch self {
        case .leading: return .leading
        case .center: return .center
        }
    }
}

/// 歌词字号档位
enum LyricsFontSize: String, CaseIterable, Identifiable {
    case standard = "standard"
    case large = "large"
    case huge = "huge"

    var id: String { rawValue }

    var title: String {
        switch self {
        case .standard: return "标准".localized
        case .large: return "放大".localized
        case .huge: return "巨幕".localized
        }
    }

    var activeFontSize: CGFloat {
        switch self {
        case .standard: return 24
        case .large: return 30
        case .huge: return 36
        }
    }

    var inactiveFontSize: CGFloat {
        switch self {
        case .standard: return 20
        case .large: return 24
        case .huge: return 28
        }
    }

    var activeTranslationSize: CGFloat {
        switch self {
        case .standard: return 18
        case .large: return 22
        case .huge: return 26
        }
    }

    var inactiveTranslationSize: CGFloat {
        switch self {
        case .standard: return 15
        case .large: return 18
        case .huge: return 21
        }
    }

    var lineSpacing: CGFloat {
        switch self {
        case .standard: return 14
        case .large: return 18
        case .huge: return 24
        }
    }
}

/// 歌词动效模式
enum LyricsAnimationMode: String, CaseIterable, Identifiable {
    case karaoke = "karaoke"
    case spotlight = "spotlight"

    var id: String { rawValue }

    var title: String {
        switch self {
        case .karaoke: return "逐字动效".localized
        case .spotlight: return "聚光灯".localized
        }
    }

    var iconName: String {
        switch self {
        case .karaoke: return "sparkles"
        case .spotlight: return "light.beacon.max"
        }
    }
}

/// 歌词显示样式持久化管理器
@Observable @MainActor
final class LyricsStyleManager {
    static let shared = LyricsStyleManager()

    var alignment: LyricsAlignment {
        didSet { UserDefaults.standard.set(alignment.rawValue, forKey: "lyrics_alignment") }
    }

    var fontSize: LyricsFontSize {
        didSet { UserDefaults.standard.set(fontSize.rawValue, forKey: "lyrics_font_size") }
    }

    var animationMode: LyricsAnimationMode {
        didSet { UserDefaults.standard.set(animationMode.rawValue, forKey: "lyrics_animation_mode") }
    }

    var isDepthBlurEnabled: Bool {
        didSet { UserDefaults.standard.set(isDepthBlurEnabled, forKey: "lyrics_depth_blur") }
    }

    var isTranslationEnabled: Bool {
        didSet { UserDefaults.standard.set(isTranslationEnabled, forKey: "lyrics_show_translation") }
    }

    var isFluidMotionEnabled: Bool {
        didSet { UserDefaults.standard.set(isFluidMotionEnabled, forKey: "lyrics_fluid_mesh") }
    }

    /// 歌词时间轴微调偏移量（毫秒）：正数延后显示，负数提前显示
    var lyricOffsetMs: Double {
        didSet { UserDefaults.standard.set(lyricOffsetMs, forKey: "lyrics_offset_ms") }
    }

    private init() {
        let alignRaw = UserDefaults.standard.string(forKey: "lyrics_alignment") ?? LyricsAlignment.leading.rawValue
        self.alignment = LyricsAlignment(rawValue: alignRaw) ?? .leading

        let sizeRaw = UserDefaults.standard.string(forKey: "lyrics_font_size") ?? LyricsFontSize.standard.rawValue
        self.fontSize = LyricsFontSize(rawValue: sizeRaw) ?? .standard

        let modeRaw = UserDefaults.standard.string(forKey: "lyrics_animation_mode")
            ?? LyricsAnimationMode.karaoke.rawValue
        self.animationMode = LyricsAnimationMode(rawValue: modeRaw) ?? .karaoke

        self.isDepthBlurEnabled = UserDefaults.standard.object(forKey: "lyrics_depth_blur") as? Bool ?? true
        self.isTranslationEnabled = UserDefaults.standard.object(forKey: "lyrics_show_translation") as? Bool ?? true
        self.isFluidMotionEnabled = UserDefaults.standard.object(forKey: "lyrics_fluid_mesh") as? Bool ?? true
        self.lyricOffsetMs = UserDefaults.standard.double(forKey: "lyrics_offset_ms")
    }
}

/// 放置在 LyricsView 顶栏的歌词样式配置按钮
struct LyricsStyleButton: View {
    @Environment(ThemeManager.self) private var themeManager
    @State private var showPopover = false
    @State private var isHovered = false

    init() {}

    var body: some View {
        Button {
            showPopover.toggle()
        } label: {
            Image(systemName: "textformat.size")
                .font(.system(size: 16, weight: .medium))
                .foregroundStyle(
                    showPopover ? themeManager.accentColor : (isHovered ? .white : .white.opacity(0.8))
                )
                .frame(width: 26, height: 26)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { isHovered = $0 }
        .help("歌词显示样式".localized)
        .popover(isPresented: $showPopover, arrowEdge: .bottom) {
            LyricsStyleSettingsPopover()
        }
    }
}

