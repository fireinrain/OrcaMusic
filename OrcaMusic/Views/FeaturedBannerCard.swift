import SwiftUI

// MARK: - Featured Banner Card (Apple Music 顶部焦点横幅卡片)

struct FeaturedBannerCard: View {
    let banner: APIBanner
    var isFocused: Bool = false
    var onSelect: (() -> Void)?
    @Environment(ThemeManager.self) private var themeManager
    @State private var isHovering = false
    @State private var isLoading = false

    var body: some View {
        Button {
            if banner.targetType == 1 {
                isLoading = true
                onSelect?()
                Task { @MainActor in
                    try? await Task.sleep(for: .milliseconds(900))
                    isLoading = false
                }
            } else {
                onSelect?()
            }
        } label: {
            VStack(alignment: .leading, spacing: 6) {
                if let type = banner.typeTitle, !type.isEmpty {
                    Text(type)
                        .font(.system(size: 11, weight: .bold))
                        .foregroundStyle(themeManager.accentColor)
                        .textCase(.uppercase)
                }

                ZStack(alignment: .bottomTrailing) {
                    CachedAsyncCoverView(
                        urlString: banner.imageUrl,
                        placeholderIcon: "photo",
                        targetSize: 380,
                        cornerRadius: 12,
                        cancelOnDisappear: true,
                        fixedSize: true,
                        customHeight: 180
                    )
                    .overlay(
                        RoundedRectangle(cornerRadius: 12)
                            .stroke(themeManager.accentColor, lineWidth: isFocused ? 2.5 : 0)
                    )

                    if isHovering || isFocused || isLoading {
                        badgeView
                            .padding(12)
                            .transition(.opacity.combined(with: .scale(scale: 0.85)))
                    }
                }
                .contentShape(RoundedRectangle(cornerRadius: 12))
                .shadow(
                    color: isFocused ? themeManager.accentColor.opacity(0.4) : .black.opacity(isHovering ? 0.2 : 0.08),
                    radius: isFocused ? 12 : (isHovering ? 10 : 5),
                    y: isFocused ? 2 : 3
                )
                .scaleEffect((isHovering || isFocused) ? 1.02 : 1.0)
            }
        }
        .buttonStyle(.plain)
        .contentShape(Rectangle())
        .frame(width: 380)
        .onHover { hovering in withAnimation(.easeInOut(duration: 0.15)) { isHovering = hovering } }
    }

    @ViewBuilder
    private var badgeView: some View {
        if isLoading {
            ZStack {
                Circle().fill(.ultraThinMaterial).frame(width: 36, height: 36).shadow(color: .black.opacity(0.3), radius: 5, y: 2)
                ProgressView().controlSize(.small)
            }
        } else if banner.targetType == 1 {
            ZStack {
                Circle().fill(themeManager.accentColor).frame(width: 36, height: 36).shadow(color: .black.opacity(0.3), radius: 5, y: 2)
                Image(systemName: "play.fill").font(.system(size: 14)).foregroundStyle(.white).offset(x: 1)
            }
        } else if banner.targetType == 10 {
            capsuleBadge(icon: "opticaldisc", title: "专辑".localized)
        } else if banner.targetType == 1000 {
            capsuleBadge(icon: "music.note.list", title: "歌单".localized)
        } else if banner.targetType == 3000 || banner.url?.hasPrefix("http") == true {
            capsuleBadge(icon: "safari", title: "活动".localized)
        }
    }

    private func capsuleBadge(icon: String, title: String) -> some View {
        HStack(spacing: 5) {
            Image(systemName: icon)
            Text(title)
        }
        .font(.system(size: 11, weight: .semibold))
        .foregroundStyle(.white)
        .padding(.horizontal, 10)
        .padding(.vertical, 6)
        .background(.ultraThinMaterial, in: Capsule())
        .shadow(color: .black.opacity(0.25), radius: 4, y: 2)
    }
}
