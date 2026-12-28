import SwiftUI
import os

// MARK: - HomeHeroTilesView Daily Recommend Tile Extension

extension HomeHeroTilesView {
    var dailyRecommendTile: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .fill(
                    LinearGradient(
                        colors: [
                            Color.orange.opacity(0.18),
                            Color.pink.opacity(0.12),
                            Color.black.opacity(0.2)
                        ],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    )
                )

            HStack(spacing: 0) {
                // 左侧主要信息区
                VStack(alignment: .leading, spacing: 0) {
                    HStack(spacing: 6) {
                        Image(systemName: "calendar")
                            .font(.system(size: 11, weight: .bold))
                            .foregroundStyle(.orange)
                        Text("每日推荐".localized)
                            .font(.system(size: 11, weight: .bold))
                            .foregroundStyle(.orange)
                            .textCase(.uppercase)
                            .tracking(0.8)
                    }

                    Spacer()

                    VStack(alignment: .leading, spacing: 4) {
                        Text(todayWeekday)
                            .font(.system(size: 12, weight: .medium))
                            .foregroundStyle(.secondary)
                        Text("每日 30 首精选推荐".localized)
                            .font(.system(size: 15, weight: .bold))
                            .foregroundStyle(.primary)
                            .lineLimit(1)
                    }

                    Spacer()

                    Button {
                        playDailyAll()
                    } label: {
                        HStack(spacing: 6) {
                            if isLoadingDaily {
                                ProgressView()
                                    .scaleEffect(0.7)
                                    .frame(width: 13, height: 13)
                            } else {
                                Image(systemName: "play.fill")
                                    .font(.system(size: 11))
                            }
                            Text("播放全部".localized)
                                .font(.system(size: 12, weight: .semibold))
                        }
                        .foregroundStyle(.white)
                        .padding(.horizontal, 14)
                        .padding(.vertical, 7)
                        .background(
                            LinearGradient(
                                colors: [.orange, .pink],
                                startPoint: .leading,
                                endPoint: .trailing
                            ),
                            in: Capsule()
                        )
                    }
                    .buttonStyle(.plain)
                    .focusable()
                }
                .padding(20)

                Spacer()

                // 右侧大日历图标视觉
                ZStack {
                    RoundedRectangle(cornerRadius: 14, style: .continuous)
                        .fill(
                            LinearGradient(
                                colors: [.orange, .pink],
                                startPoint: .topLeading,
                                endPoint: .bottomTrailing
                            )
                        )
                        .frame(width: 80, height: 80)
                        .shadow(color: .orange.opacity(0.35), radius: 10, y: 5)

                    VStack(spacing: 2) {
                        Text(todayWeekday.prefix(2))
                            .font(.system(size: 11, weight: .bold))
                            .foregroundStyle(.white.opacity(0.85))
                        Text(todayDayNumber)
                            .font(.system(size: 32, weight: .heavy, design: .rounded))
                            .foregroundStyle(.white)
                    }
                }
                .padding(.trailing, 22)
            }

            // 悬停渐变边框
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .strokeBorder(
                    LinearGradient(
                        colors: isHoveringDaily
                            ? [Color.orange.opacity(0.6), Color.pink.opacity(0.3)]
                            : [Color.white.opacity(0.08), Color.white.opacity(0.02)],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    ),
                    lineWidth: 1
                )
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .frame(height: 164)
        .contentShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
        .onHover { hovering in
            withAnimation(.easeInOut(duration: 0.18)) {
                isHoveringDaily = hovering
            }
        }
        .onTapGesture {
            selection = "daily"
        }
    }

    func playDailyAll() {
        isLoadingDaily = true
        Task {
            do {
                let songs = try await NetworkManager.shared.dailyRecommendSongs()
                if !songs.isEmpty {
                    player.playAll(songs)
                }
            } catch {
                AppLogger.ui.error("一键播放每日推荐失败: \(error.localizedDescription, privacy: .public)")
            }
            isLoadingDaily = false
        }
    }
}
