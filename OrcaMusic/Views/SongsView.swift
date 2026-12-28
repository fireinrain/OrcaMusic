//
//  SongsView.swift
//  OrcaMusic
//
//  Created by go love on 10/7/26.
//

import SwiftUI
import os

struct SongsView: View {
    @State private var songs: [APISong] = []
    @State private var isLoading = true
    @State private var chartName = "热歌榜"

    var body: some View {
        ScrollView {
            LazyVStack(spacing: 0) {
                ForEach(songs.indexed()) { item in
                    UnifiedSongRow(song: item.element, index: item.index + 1, allSongs: songs)
                }
            }
            .padding(.bottom, 80)
        }
        .safeAreaInset(edge: .top, spacing: 0) {
            VStack(alignment: .leading, spacing: 0) {
                VStack(alignment: .leading) {
                    Text("歌曲".localized)
                        .font(.largeTitle.bold())
                    if !songs.isEmpty {
                        Text(String(format: "%d 首歌曲 · %@".localized, songs.count, chartName.localized))
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                    }
                }
                .padding(.horizontal, 24)
                .padding(.top, 12)
                .padding(.bottom, 16)

                if isLoading {
                    ProgressView("加载中...".localized)
                        .frame(maxWidth: .infinity, minHeight: 80)
                } else {
                    if !songs.isEmpty {
                        PlaybackActionBar(songs: songs)
                            .padding(.horizontal, 24)
                            .padding(.bottom, 12)
                    }
                    SongTableHeader()
                }
            }
            .background(StickyHeaderBackground())
        }
        .task { await loadSongs() }
    }

    private func loadSongs() async {
        isLoading = true
        do {
            let charts = try await NetworkManager.shared.toplist()
            if let first = charts.first {
                chartName = first.name
                songs = try await NetworkManager.shared.playlistTracks(id: first.id, limit: 50)
            }
        } catch {
            AppLogger.ui.error("SongsView 加载失败: \(error.localizedDescription, privacy: .public)")
        }
        isLoading = false
    }
}

#Preview {
    SongsView()
        .environment(PlayerManager())
        .environment(ThemeManager.shared)
        .environment(LanguageManager.shared)
}
