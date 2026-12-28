import SwiftUI

// MARK: - Radio Banner Card

struct RadioBannerCard: View {
    let banner: APIDJBanner
    var onSelect: (() -> Void)?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var isHovering = false
    @State private var isLoading = false

    var body: some View {
        Button {
            isLoading = true
            onSelect?()
            Task { @MainActor in
                try? await Task.sleep(for: .milliseconds(900))
                isLoading = false
            }
        } label: {
            VStack(alignment: .leading, spacing: 6) {
                if let type = banner.typeTitle, !type.isEmpty {
                    Text(type)
                        .font(.system(size: 11, weight: .bold))
                        .foregroundStyle(.pink)
                        .textCase(.uppercase)
                }

                ZStack(alignment: .bottomTrailing) {
                    CachedAsyncCoverView(
                        urlString: banner.displayPic ?? banner.pic?.httpsURL,
                        placeholderIcon: "dot.radiowaves.left.and.right",
                        targetSize: 380,
                        cornerRadius: 12,
                        cancelOnDisappear: true,
                        fixedSize: true,
                        customHeight: 180
                    )

                    if isHovering || isLoading {
                        ZStack {
                            Circle()
                                .fill(isLoading ? Color.black.opacity(0.6) : Color.pink)
                                .frame(width: 40, height: 40)
                                .shadow(color: .black.opacity(0.3), radius: 5, y: 2)
                            if isLoading {
                                ProgressView().controlSize(.small).tint(.white)
                            } else {
                                Image(systemName: "play.fill")
                                    .font(.system(size: 16))
                                    .foregroundStyle(.white)
                                    .offset(x: 1)
                            }
                        }
                        .padding(14)
                        .transition(.opacity.combined(with: .scale(scale: 0.85)))
                    }
                }
                .contentShape(RoundedRectangle(cornerRadius: 12))
                .shadow(color: .black.opacity(isHovering ? 0.2 : 0.08), radius: isHovering ? 10 : 5, y: 3)
                .scaleEffect(isHovering && !reduceMotion ? 1.02 : 1.0)
            }
        }
        .buttonStyle(.plain)
        .contentShape(Rectangle())
        .frame(width: 380)
        .onHover { hovering in
            withAnimation(reduceMotion ? nil : .easeInOut(duration: 0.15)) {
                isHovering = hovering
            }
        }
    }
}

// MARK: - Radio Station Card (复用通用 SquareMediaCard)

struct RadioStationCard: View {
    let radio: APIDJRadio
    var onSelect: (() -> Void)?
    var onQuickPlay: (() -> Void)?

    var body: some View {
        SquareMediaCard(
            coverURL: radio.displayCover ?? radio.picUrl,
            placeholderIcon: "dot.radiowaves.left.and.right",
            targetSize: 170,
            fixedWidth: 170,
            hoverDelayMs: 150,
            onSelect: onSelect,
            onPlay: onQuickPlay.map { action in { action() } }
        ) {
            VStack(alignment: .leading, spacing: 3) {
                Text(radio.name)
                    .font(.system(size: 13, weight: .medium))
                    .foregroundStyle(.primary)
                    .lineLimit(1)

                HStack(spacing: 4) {
                    if let cat = radio.category, !cat.isEmpty {
                        Text(cat).font(.system(size: 11)).foregroundStyle(.pink)
                    }
                    if !radio.displaySubCount.isEmpty {
                        Text("· \(radio.displaySubCount)").font(.system(size: 11)).foregroundStyle(.secondary)
                    }
                }
                .lineLimit(1)
            }
        }
    }
}
