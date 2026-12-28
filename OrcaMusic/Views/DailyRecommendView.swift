//
//  DailyRecommendView.swift
//  OrcaMusic
//
//  Created by go love on 10/26/26.
//

import SwiftUI
import os

struct DailyRecommendView: View {
    @Environment(ThemeManager.self) private var themeManager
    @State private var songs: [APISong] = []
    @State private var isLoading = true
    @State private var errorMessage: String?
    @State private var tableWidth: CGFloat = 0

    var body: some View {
        ScrollView {
            if isLoading {
                ProgressView("加载每日推荐...".localized)
                    .frame(maxWidth: .infinity, minHeight: 200)
            } else if let error = errorMessage {
                ContentStateView(
                    icon: "lock.circle",
                    title: error,
                    subtitle: "每日推荐需要登录网易云音乐账号".localized,
                    iconSize: 40
                )
            } else if songs.isEmpty {
                ContentStateView(icon: "music.note", title: "暂无推荐歌曲".localized)
            } else {
                LazyVStack(spacing: 0) {
                    ForEach(songs.indexed()) { item in
                        UnifiedSongRow(
                            song: item.element,
                            index: item.index + 1,
                            allSongs: songs
                        )
                    }
                }
                .measureTableWidth($tableWidth)
                .padding(.bottom, 80)
            }
        }
        .safeAreaInset(edge: .top, spacing: 0) {
            VStack(spacing: 0) {
                headerSection
                    .padding(.horizontal, 24)
                    .padding(.top, 16)
                if !songs.isEmpty {
                    SongTableHeader()
                        .tableHeaderFrame(measuredWidth: tableWidth)
                }
            }
            .frame(height: 200)
            .background(StickyHeaderBackground())
            .zIndex(2)
        }
        .task { await loadDailySongs() }
    }

    private var headerSection: some View {
        HStack(spacing: 24) {
            ZStack {
                RoundedRectangle(cornerRadius: 16)
                    .fill(LinearGradient(
                        colors: themeManager.currentTheme.gradientColors,
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    ))
                    .frame(width: 140, height: 140)
                    .shadow(color: themeManager.accentColor.opacity(0.3), radius: 12, y: 6)

                VStack(spacing: 4) {
                    Text(SharedFormatters.todayWeekday)
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(.white.opacity(0.85))
                        .textCase(.uppercase)

                    Text(SharedFormatters.todayDayNumber)
                        .font(.system(size: 52, weight: .bold, design: .rounded))
                        .foregroundStyle(.white)
                }
            }

            VStack(alignment: .leading, spacing: 6) {
                Text("专属推荐".localized)
                    .font(.caption.bold())
                    .foregroundStyle(.secondary)
                    .textCase(.uppercase)

                Text("每日推荐".localized)
                    .font(.system(size: 28, weight: .bold))

                Text("符合你口味的专属歌单 · 每日 6:00 更新".localized)
                    .font(.system(size: 13))
                    .foregroundStyle(.secondary)

                Spacer()

                PlaybackActionBar(
                    songs: songs,
                    playTitle: "播放全部".localized,
                    downloadHelpText: "下载全部推荐歌曲到本地".localized
                )
                .padding(.bottom, 12)
            }
        }
    }

    private func loadDailySongs() async {
        isLoading = true
        errorMessage = nil
        do {
            if !NetworkManager.shared.isLoggedIn {
                errorMessage = "请先登录账号".localized
            } else {
                songs = try await NetworkManager.shared.dailyRecommendSongs()
            }
        } catch {
            AppLogger.ui.error("加载每日推荐失败: \(error.localizedDescription, privacy: .public)")
            errorMessage = "获取每日推荐失败，请确认是否已登录".localized
        }
        isLoading = false
    }
}

#Preview {
    DailyRecommendView()
        .environment(PlayerManager())
        .environment(ThemeManager.shared)
        .environment(LanguageManager.shared)
}
