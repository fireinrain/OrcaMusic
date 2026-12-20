import SwiftUI

/// 逐字卡拉OK动效歌词单行组件（单层硬件裁剪，支持全屏与桌面歌词复用）
struct KaraokeLyricLineView: View {
    @Environment(ThemeManager.self) private var themeManager

    let text: String
    let isActive: Bool
    let progress: Double
    let font: Font
    let textAlignment: TextAlignment
    var inactiveColor: Color = Color.white.opacity(0.35)
    var customGradient: [Color]?

    private var activeGradient: LinearGradient {
        if let custom = customGradient, !custom.isEmpty {
            return LinearGradient(colors: custom, startPoint: .top, endPoint: .bottom)
        }
        return themeManager.lyricSoftGradient
    }

    var body: some View {
        if isActive && progress > 0.0 && progress < 1.0 {
            let safeProgress = min(1.0, max(0.0, progress))
            ZStack(alignment: .leading) {
                Text(text)
                    .font(font)
                    .multilineTextAlignment(textAlignment)
                    .foregroundStyle(inactiveColor)

                Text(text)
                    .font(font)
                    .multilineTextAlignment(textAlignment)
                    .foregroundStyle(activeGradient)
                    .mask(alignment: .leading) {
                        GeometryReader { geo in
                            Rectangle()
                                .frame(width: max(0, geo.size.width * safeProgress))
                                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
                        }
                    }
            }
        } else if isActive && progress >= 1.0 {
            Text(text)
                .font(font)
                .multilineTextAlignment(textAlignment)
                .foregroundStyle(activeGradient)
        } else {
            Text(text)
                .font(font)
                .multilineTextAlignment(textAlignment)
                .foregroundStyle(inactiveColor)
        }
    }
}
