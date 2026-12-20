//
//  PlaylistSquareView.swift
//  OrcaMusic
//
//  Created by go love on 11/8/26.
//

import SwiftUI
import os

struct PlaylistSquareView: View {
    @Binding var selection: String?
    @Environment(PlayerManager.self) private var player
    @Environment(ThemeManager.self) private var themeManager

    private let categories = [
        "精选", "华语", "流行", "摇滚", "民谣", "电子",
        "欧美", "说唱", "ACG", "轻音乐", "影视原声",
        "古典", "爵士", "R&B/Soul", "古风", "怀旧"
    ]

    @State private var selectedCategory: String = "精选"
    @State private var playlists: [APIPlaylist] = []
    @State private var isLoading = false
    @State private var isLoadingMore = false
    @State private var hasMore = true
    @State private var offset = 0
    @State private var searchText = ""
    @State private var errorMessage: String?

    private let pageSize = 60
    private let columns = [GridItem(.adaptive(minimum: 170, maximum: 220), spacing: 22)]

    init(selection: Binding<String?>? = nil) {
        self._selection = selection ?? .constant("playlistSquare")
    }

    private func computeFilteredPlaylists() -> [APIPlaylist] {
        let query = searchText.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !query.isEmpty else { return playlists }
        return playlists.filter { playlist in
            playlist.name.lowercased().contains(query) ||
            (playlist.creator?.nickname?.lowercased().contains(query) ?? false) ||
            (playlist.description?.lowercased().contains(query) ?? false)
        }
    }

    var body: some View {
        let currentPlaylists = computeFilteredPlaylists()

        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                if isLoading && playlists.isEmpty {
                    VStack(spacing: 12) {
                        ProgressView().controlSize(.large)
                        Text("正在加载歌单...".localized)
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                    }
                    .frame(maxWidth: .infinity, minHeight: 300)
                } else if let error = errorMessage, playlists.isEmpty {
                    ContentStateView(
                        icon: "exclamationmark.triangle",
                        title: "加载失败".localized,
                        subtitle: error,
                        iconSize: 38,
                        minHeight: 300,
                        actionTitle: "重试".localized,
                        onAction: { Task { await loadPlaylists(refresh: true, force: true) } }
                    )
                } else if currentPlaylists.isEmpty {
                    ContentStateView(
                        icon: "music.note.list",
                        title: "未找到相关歌单".localized,
                        iconSize: 40,
                        minHeight: 300,
                        actionTitle: searchText.isEmpty ? nil : "清空搜索".localized,
                        onAction: searchText.isEmpty ? nil : { searchText = "" }
                    )
                } else {
                    playlistGrid(currentPlaylists)
                }

                Spacer(minLength: 120)
            }
            .padding(.horizontal, 28)
            .padding(.top, 18)
        }
        .safeAreaInset(edge: .top, spacing: 0) {
            VStack(alignment: .leading, spacing: 10) {
                headerSection
                categoryBar
                Divider().opacity(0.4)
            }
            .padding(.horizontal, 28)
            .padding(.top, 14)
//            .padding(.bottom, 6)
//            .background(Color(nsColor: .windowBackgroundColor))
            .background(.ultraThinMaterial)
        }
        .task(id: selectedCategory) {
            await loadPlaylists(refresh: true)
        }
    }

    private var headerSection: some View {
        HStack(alignment: .bottom) {
            VStack(alignment: .leading, spacing: 4) {
                Text("歌单广场".localized)
                    .font(.system(size: 32, weight: .bold))
                Text("精选优质歌单，沉浸纯粹音乐世界".localized)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }

            Spacer()

            HStack(spacing: 12) {
                InlineSearchField(placeholder: "搜索歌单...".localized, text: $searchText, width: 200)

                Button {
                    Task { await loadPlaylists(refresh: true, force: true) }
                } label: {
                    Image(systemName: "arrow.clockwise")
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(.secondary)
                        .padding(8)
                        .background(.quaternary.opacity(0.5), in: Circle())
                }
                .buttonStyle(.plain)
                .help("刷新".localized)
            }
        }
    }

    private var categoryBar: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(categories, id: \.self) { cat in
                    let isSelected = (selectedCategory == cat)
                    Button {
                        if selectedCategory != cat {
                            withAnimation(.easeInOut(duration: 0.2)) { selectedCategory = cat }
                        }
                    } label: {
                        Text(cat.localized)
                            .font(.system(size: 13, weight: isSelected ? .semibold : .regular))
                            .foregroundStyle(isSelected ? .white : .primary)
                            .padding(.horizontal, 14)
                            .padding(.vertical, 7)
                            .background(
                                Capsule().fill(isSelected ? themeManager.accentColor : Color.primary.opacity(0.06))
                            )
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.vertical, 4)
        }
    }

    private func playlistGrid(_ items: [APIPlaylist]) -> some View {
        VStack(spacing: 24) {
            LazyVGrid(columns: columns, spacing: 22) {
                ForEach(items) { playlist in
                    OfficialPlaylistCard(
                        playlist: playlist,
                        onSelect: { selection = "playlist_\(playlist.id)" },
                        onPlay: { Task { await player.loadAndPlayPlaylist(id: playlist.id) } }
                    )
                    .equatable()
                }
            }

            if hasMore && searchText.isEmpty {
                Button {
                    Task { await loadMorePlaylists() }
                } label: {
                    HStack(spacing: 6) {
                        if isLoadingMore {
                            ProgressView().controlSize(.small)
                        } else {
                            Image(systemName: "arrow.down.circle")
                        }
                        Text(isLoadingMore ? "正在加载...".localized : "加载更多歌单".localized)
                            .font(.system(size: 13, weight: .medium))
                    }
                    .padding(.horizontal, 20)
                    .padding(.vertical, 10)
                    .background(.quaternary.opacity(0.6), in: Capsule())
                }
                .buttonStyle(.plain)
                .disabled(isLoadingMore)
                .padding(.top, 12)
            }
        }
    }

    private func loadPlaylists(refresh: Bool = false, force: Bool = false) async {
        if refresh {
            isLoading = true
            offset = 0
            errorMessage = nil
        }

        do {
            let list = try await NetworkManager.shared.officialPlaylists(
                cat: selectedCategory,
                limit: pageSize,
                offset: 0,
                forceRefresh: force
            )
            let filtered = list.filter(\.isOfficial)
            playlists = filtered
            offset = filtered.count
            hasMore = list.count >= pageSize
        } catch {
            errorMessage = error.localizedDescription
        }
        isLoading = false
    }

    private func loadMorePlaylists() async {
        guard !isLoadingMore && hasMore else { return }
        isLoadingMore = true

        do {
            let nextBatch = try await NetworkManager.shared.officialPlaylists(
                cat: selectedCategory,
                limit: pageSize,
                offset: offset,
                forceRefresh: false
            )
            let filtered = nextBatch.filter(\.isOfficial)
            let existingIds = Set(playlists.map(\.id))
            playlists.append(contentsOf: filtered.filter { !existingIds.contains($0.id) })
            offset += nextBatch.count
            hasMore = nextBatch.count >= pageSize
        } catch {
            AppLogger.ui.error("加载更多歌单失败: \(error.localizedDescription, privacy: .public)")
        }
        isLoadingMore = false
    }
}
