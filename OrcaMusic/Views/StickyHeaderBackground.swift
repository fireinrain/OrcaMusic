import SwiftUI
import AppKit

/// 粘性页面标题栏轻量背景：用高不透明度动态窗口底色 + 主题微光替代实时 `.ultraThinMaterial` 背景模糊，
/// 避免滚动时每帧对标题栏下方内容重新做高斯采样，同时保持与毛玻璃窗口一致的观感。
struct StickyHeaderBackground: View {
    @Environment(ThemeManager.self) private var themeManager

    var body: some View {
        ZStack {
            Color(nsColor: .windowBackgroundColor).opacity(0.88)
            LinearGradient(
                colors: [themeManager.accentColor.opacity(0.06), Color.clear],
                startPoint: .top,
                endPoint: .bottom
            )
        }
        .overlay(alignment: .bottom) {
            Rectangle()
                .fill(Color.primary.opacity(0.06))
                .frame(height: 0.5)
        }
    }
}
