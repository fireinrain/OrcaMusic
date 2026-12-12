//
//  PlaylistSquareView.swift
//  glMusic
//
//  Created by go love on 11/8/26.
//

import SwiftUI
import os

/// 歌单广场视图（只显示官方歌单）
struct PlaylistSquareView: View {
    @Binding var selection: String?
    @Environment(PlayerManager.self) private var player
    @Environment(ThemeManager.self) private var themeManager
    @Environment(LanguageManager.self) private var languageManager

    // 分类列表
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

    private var filteredPlaylists: [APIPlaylist] {
        let query = searchText.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !query.isEmpty else { return playlists }
        return playlists.filter { playlist in
            playlist.name.lowercased().contains(query) ||
            (playlist.creator?.nickname?.lowercased().contains(query) ?? false) ||
            (playlist.description?.lowercased().contains(query) ?? false)
        }
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {


                // MARK: - Content Body
                if isLoading && playlists.isEmpty {
                    loadingView
                } else if let error = errorMessage, playlists.isEmpty {
                    errorView(error)
                } else if filteredPlaylists.isEmpty {
                    emptyView
                } else {
                    playlistGrid
                }

                Spacer(minLength: 120)
            }
            .padding(.horizontal, 28)
            .padding(.top, 18)
        }
        .safeAreaInset(edge: .top, spacing: 0) {
            VStack(alignment: .leading, spacing: 10) {
                // MARK: - Header
                headerSection

                // MARK: - Category Filter Bar
                categoryBar

                Divider()
                    .opacity(0.4)
            }
            .padding(.horizontal, 28)
            .padding(.top, 14)
            .padding(.bottom, 6)
            .background(Color(nsColor: .windowBackgroundColor))
        }
        .task(id: selectedCategory) {
            await loadPlaylists(refresh: true)
        }
    }

    // MARK: - Header Section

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

            // 搜索框与刷新按钮
            HStack(spacing: 12) {
                searchField

                Button {
                    Task { await loadPlaylists(refresh: true, force: true) }
                } label: {
                    Image(systemName: "arrow.clockwise")
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(.secondary)
                        .padding(8)
                        .background(.quaternary.opacity(0.5))
                        .clipShape(Circle())
                }
                .buttonStyle(.plain)
                .help("刷新".localized)
            }
        }
    }

    // MARK: - Search Field

    private var searchField: some View {
        HStack(spacing: 6) {
            Image(systemName: "magnifyingglass")
                .font(.system(size: 11))
                .foregroundStyle(.tertiary)

            TextField("搜索歌单...".localized, text: $searchText)
                .textFieldStyle(.plain)
                .font(.system(size: 12))

            if !searchText.isEmpty {
                Button {
                    searchText = ""
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                }
                .buttonStyle(.plain)
            }
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 6)
        .frame(width: 200)
        .background(.quaternary.opacity(0.6))
        .clipShape(RoundedRectangle(cornerRadius: 8))
    }

    // MARK: - Category Bar

    private var categoryBar: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(categories, id: \.self) { cat in
                    let isSelected = (selectedCategory == cat)
                    Button {
                        if selectedCategory != cat {
                            withAnimation(.easeInOut(duration: 0.2)) {
                                selectedCategory = cat
                            }
                        }
                    } label: {
                        Text(cat.localized)
                            .font(.system(size: 13, weight: isSelected ? .semibold : .regular))
                            .foregroundStyle(isSelected ? .white : .primary)
                            .padding(.horizontal, 14)
                            .padding(.vertical, 7)
                            .background(
                                Capsule()
                                    .fill(isSelected ? themeManager.accentColor : Color.primary.opacity(0.06))
                            )
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.vertical, 4)
        }
    }

    // MARK: - Playlist Grid

    private var playlistGrid: some View {
        VStack(spacing: 24) {
            LazyVGrid(columns: columns, spacing: 22) {
                ForEach(filteredPlaylists) { playlist in
                    OfficialPlaylistCard(
                        playlist: playlist,
                        onSelect: {
                            selection = "playlist_\(playlist.id)"
                        },
                        onPlay: {
                            playPlaylist(playlist)
                        }
                    )
                    .equatable()
                }
            }

            // 加载更多区域
            if hasMore && searchText.isEmpty {
                Button {
                    Task { await loadMorePlaylists() }
                } label: {
                    HStack(spacing: 6) {
                        if isLoadingMore {
                            ProgressView()
                                .controlSize(.small)
                        } else {
                            Image(systemName: "arrow.down.circle")
                        }
                        Text(isLoadingMore ? "正在加载...".localized : "加载更多歌单".localized)
                            .font(.system(size: 13, weight: .medium))
                    }
                    .padding(.horizontal, 20)
                    .padding(.vertical, 10)
                    .background(.quaternary.opacity(0.6))
                    .clipShape(Capsule())
                }
                .buttonStyle(.plain)
                .disabled(isLoadingMore)
                .padding(.top, 12)
            }
        }
    }

    // MARK: - States

    private var loadingView: some View {
        VStack(spacing: 12) {
            ProgressView()
                .controlSize(.large)
            Text("正在加载歌单...".localized)
                .font(.subheadline)
                .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, minHeight: 300)
    }

    private func errorView(_ error: String) -> some View {
        VStack(spacing: 14) {
            Image(systemName: "exclamationmark.triangle")
                .font(.system(size: 38))
                .foregroundStyle(.secondary)

            Text("加载失败".localized)
                .font(.headline)

            Text(error)
                .font(.caption)
                .foregroundStyle(.secondary)

            Button("重试".localized) {
                Task { await loadPlaylists(refresh: true, force: true) }
            }
            .buttonStyle(.borderedProminent)
            .tint(themeManager.accentColor)
        }
        .frame(maxWidth: .infinity, minHeight: 300)
    }

    private var emptyView: some View {
        VStack(spacing: 12) {
            Image(systemName: "music.note.list")
                .font(.system(size: 40))
                .foregroundStyle(.tertiary)

            Text("未找到相关歌单".localized)
                .font(.headline)
                .foregroundStyle(.secondary)

            if !searchText.isEmpty {
                Button("清空搜索".localized) {
                    searchText = ""
                }
                .buttonStyle(.bordered)
            }
        }
        .frame(maxWidth: .infinity, minHeight: 300)
    }

    // MARK: - Data Loading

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

            // 再次确保只展示官方歌单
            let filtered = list.filter { $0.isOfficial }
            self.playlists = filtered
            self.offset = filtered.count
            self.hasMore = list.count >= pageSize
            self.isLoading = false
        } catch {
            self.errorMessage = error.localizedDescription
            self.isLoading = false
        }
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

            let filtered = nextBatch.filter { $0.isOfficial }
            let existingIds = Set(self.playlists.map(\.id))
            let newItems = filtered.filter { !existingIds.contains($0.id) }

            self.playlists.append(contentsOf: newItems)
            self.offset += nextBatch.count
            self.hasMore = nextBatch.count >= pageSize
        } catch {
            AppLogger.ui.error("加载更多歌单失败: \(error.localizedDescription, privacy: .public)")
        }

        isLoadingMore = false
    }

    private func playPlaylist(_ playlist: APIPlaylist) {
        Task {
            do {
                let songs = try await NetworkManager.shared.playlistTracks(id: playlist.id, limit: 50)
                if !songs.isEmpty {
                    player.playAll(songs)
                }
            } catch {
                AppLogger.ui.error("加载歌单失败: \(error.localizedDescription, privacy: .public)")
            }
        }
    }
}

