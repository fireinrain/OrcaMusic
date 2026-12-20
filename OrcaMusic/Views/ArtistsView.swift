//
//  ArtistsView.swift
//  OrcaMusic
//
//  Created by go love on 10/23/26.
//

import SwiftUI
import os

struct ArtistsView: View {
    @Binding var selection: String?
    @State private var artists: [APIArtistDetail] = []
    @State private var isLoading = true

    init(selection: Binding<String?>? = nil) {
        self._selection = selection ?? .constant("artists")
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                HStack(alignment: .lastTextBaseline) {
                    Text("艺人".localized)
                        .font(.largeTitle.bold())
                    Spacer()
                    if !artists.isEmpty {
                        Text("热门艺人".localized)
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                    }
                }
                .padding(.horizontal, 24)
                .padding(.top, 12)

                if isLoading {
                    ProgressView("加载中...".localized)
                        .frame(maxWidth: .infinity, minHeight: 200)
                } else {
                    Divider().padding(.horizontal, 24)

                    LazyVStack(spacing: 0) {
                        ForEach(artists) { artist in
                            APIArtistRow(artist: artist) {
                                selection = "artist_\(artist.id)"
                            }
                            .equatable()
                        }
                    }
                }

                Spacer(minLength: 80)
            }
        }
        .task { await loadArtists() }
    }

    private func loadArtists() async {
        isLoading = true
        do {
            artists = try await NetworkManager.shared.topArtists(limit: 30)
        } catch {
            AppLogger.ui.error("ArtistsView 加载失败: \(error.localizedDescription, privacy: .public)")
        }
        isLoading = false
    }
}

// MARK: - Artist Row (独立轻量化 Cell，遵循 Equatable 隔绝外部重绘)

struct APIArtistRow: View, Equatable {
    let artist: APIArtistDetail
    var onSelect: (() -> Void)?
    @State private var isHovered = false

    static func == (lhs: APIArtistRow, rhs: APIArtistRow) -> Bool {
        lhs.artist.id == rhs.artist.id &&
        lhs.artist.name == rhs.artist.name &&
        lhs.artist.avatarUrl == rhs.artist.avatarUrl &&
        lhs.artist.albumSize == rhs.artist.albumSize
    }

    var body: some View {
        HStack(spacing: 14) {
            CachedAsyncCoverView(
                urlString: artist.avatarUrl,
                placeholderIcon: "person.fill",
                targetSize: 48,
                cornerRadius: 24,
                cancelOnDisappear: true,
                fixedSize: true
            )

            VStack(alignment: .leading, spacing: 2) {
                Text(artist.name)
                    .font(.system(size: 15, weight: .medium))
                if let albums = artist.albumSize {
                    Text(String(format: "%d 张专辑".localized, albums))
                        .font(.system(size: 12))
                        .foregroundStyle(.secondary)
                }
            }

            Spacer()

            Image(systemName: "chevron.right")
                .font(.system(size: 12)).foregroundStyle(.tertiary)
        }
        .padding(.horizontal, 24)
        .padding(.vertical, 8)
        .background(isHovered ? Color.primary.opacity(0.04) : .clear)
        .contentShape(Rectangle())
        .onHover { isHovered = $0 }
        .onTapGesture {
            onSelect?()
        }
    }
}

#Preview {
    ArtistsView()
        .environment(PlayerManager())
        .environment(ThemeManager.shared)
        .environment(LanguageManager.shared)
}
