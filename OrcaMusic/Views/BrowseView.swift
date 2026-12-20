//
//  BrowseView.swift
//  OrcaMusic
//
//  Created by go love on 11/2/26.
//

import SwiftUI
import os

/// 榜单浏览视图
struct BrowseView: View {
    @Binding var selection: String?
    @Environment(PlayerManager.self) private var player
    @State private var charts: [APIPlaylist] = BrowseDataCache.store.cached ?? []
    @State private var isLoading = BrowseDataCache.store.cached == nil

    init(selection: Binding<String?>? = nil) {
        self._selection = selection ?? .constant("browse")
    }

    private let columns = [GridItem(.adaptive(minimum: 160, maximum: 200), spacing: 20)]

    var body: some View {
        ScrollView {
            VStack(alignment: .leading) {
                Text("排行榜".localized)
                    .font(.largeTitle.bold())
                    .padding(.horizontal, 24)
                    .padding(.top, 12)
                Text("实时追踪全网最热音乐趋势".localized)
                    .font(.headline)
                    .padding(.horizontal, 24)
                    .padding(.bottom,12)
                    .foregroundColor(Color.gray)

                if isLoading {
                    ProgressView("加载中...".localized)
                        .frame(maxWidth: .infinity, minHeight: 200)
                } else {
                   

                    LazyVGrid(columns: columns, spacing: 24) {
                        ForEach(charts) { chart in
                            BrowseChartCard(
                                chart: chart,
                                onSelect: { selection = "playlist_\(chart.id)" },
                                onPlay: { await player.loadAndPlayPlaylist(id: chart.id) }
                            )
                            .equatable()
                        }
                    }
                    .padding(.horizontal, 24)
                }

                Spacer(minLength: 80)
            }
        }
        .task { await loadCharts() }
    }

    private func loadCharts() async {
        if let cached = BrowseDataCache.store.cached, BrowseDataCache.store.isFresh {
            if charts.isEmpty { charts = cached }
            isLoading = false
            return
        }
        if charts.isEmpty { isLoading = true }
        do {
            let fetched = try await NetworkManager.shared.toplist()
            charts = fetched
            BrowseDataCache.store.save(fetched)
        } catch {
            AppLogger.ui.error("BrowseView 加载失败: \(error.localizedDescription, privacy: .public)")
        }
        isLoading = false
    }
}

struct BrowseChartCard: View, Equatable {
    let chart: APIPlaylist
    var onSelect: (() -> Void)?
    var onPlay: (() async -> Void)?

    static func == (lhs: BrowseChartCard, rhs: BrowseChartCard) -> Bool {
        lhs.chart.id == rhs.chart.id &&
        lhs.chart.name == rhs.chart.name &&
        lhs.chart.displayCover == rhs.chart.displayCover &&
        lhs.chart.playCount == rhs.chart.playCount
    }

    var body: some View {
        SquareMediaCard(
            coverURL: chart.displayCover,
            placeholderIcon: "music.note.list",
            targetSize: 170,
            fixedWidth: 170,
            hoverDelayMs: 45,
            onSelect: onSelect,
            onPlay: onPlay
        ) {
            VStack(alignment: .leading, spacing: 3) {
                Text(chart.name)
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(.primary)
                    .lineLimit(2)
                    .multilineTextAlignment(.leading)

                if let count = chart.playCount {
                    Text(SharedFormatters.playCount(count) + " " + "次播放".localized)
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
            }
        }
    }
}

@MainActor
enum BrowseDataCache {
    static let store = TimedMemoryCache<[APIPlaylist]>(ttl: 600)
}
