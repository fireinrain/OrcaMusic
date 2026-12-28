//
//  CustomPlaylistDetailView.swift
//  OrcaMusic
//
//  Created by go love on 11/10/26.
//

import SwiftUI

struct CustomPlaylistDetailView: View {
    let playlistId: String
    var onBack: (() -> Void)?
    var onDelete: (() -> Void)?

    @Environment(ThemeManager.self) private var themeManager
    private var playlistManager = CustomPlaylistManager.shared

    @State private var showRenameSheet = false
    @State private var newName = ""
    @State private var newDesc = ""
    @State private var showDeleteConfirm = false
    @State private var tableWidth: CGFloat = 0

    init(playlistId: String, onBack: (() -> Void)? = nil, onDelete: (() -> Void)? = nil) {
        self.playlistId = playlistId
        self.onBack = onBack
        self.onDelete = onDelete
    }

    private var playlist: CustomPlaylist? {
        playlistManager.playlist(withId: playlistId)
    }

    var body: some View {
        ScrollView {
            if let currentPlaylist = playlist {
                if currentPlaylist.songs.isEmpty {
                    ContentStateView(
                        icon: "music.note",
                        title: "歌单暂无歌曲".localized,
                        subtitle: "在任意歌曲右键选择「添加到歌单」即可收藏至此".localized
                    )
                    .padding(.top, 40)
                } else {
                    LazyVStack(spacing: 0) {
                        ForEach(currentPlaylist.songs.indexed()) { item in
                            UnifiedSongRow(
                                song: item.element,
                                index: item.index + 1,
                                allSongs: currentPlaylist.songs,
                                onDeleteFromPlaylist: {
                                    playlistManager.removeSong(songId: item.element.id, fromPlaylistId: playlistId)
                                }
                            )
                        }
                    }
                    .measureTableWidth($tableWidth)
                    .padding(.bottom, 120)
                }
            } else {
                ContentStateView(icon: "music.note", title: "歌单不存在或已删除".localized)
                    .padding(.bottom, 120)
            }
        }
        .safeAreaInset(edge: .top, spacing: 0) {
            VStack(spacing: 0) {
                HStack(alignment: .top) {
                    if let onBack {
                        DetailBackButton(onBack: onBack)
                    }
                    if let currentPlaylist = playlist {
                        headerSection(currentPlaylist)
                            .padding(.leading, onBack == nil ? 24 : 0)
                            .padding(.trailing, 24)
                    }
                }
                if let currentPlaylist = playlist, !currentPlaylist.songs.isEmpty {
                    SongTableHeader()
                        .tableHeaderFrame(measuredWidth: tableWidth)
                }
            }
            .background(StickyHeaderBackground())
            .zIndex(1)
        }
        .padding(.top, 6)
        .sheet(isPresented: $showRenameSheet) {
            renameSheet
        }
        .confirmationDialog(
            "确认删除该自建歌单？".localized,
            isPresented: $showDeleteConfirm,
            titleVisibility: .visible
        ) {
            Button("删除歌单".localized, role: .destructive) {
                playlistManager.deletePlaylist(id: playlistId)
                onDelete?()
            }
            Button("取消".localized, role: .cancel) {}
        } message: {
            Text("歌单删除后不可恢复，但不会删除已下载的本地歌曲文件。".localized)
        }
    }

    private func headerSection(_ currentPlaylist: CustomPlaylist) -> some View {
        HStack(alignment: .top) {
            CachedAsyncCoverView(
                urlString: currentPlaylist.coverUrl,
                placeholderIcon: "music.note.list",
                targetSize: 180,
                cornerRadius: 12
            )
            .frame(width: 180, height: 180)
            .shadow(color: .black.opacity(0.15), radius: 6, y: 3)

            VStack(alignment: .leading, spacing: 8) {
                Text("自建歌单".localized)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .textCase(.uppercase)

                Text(currentPlaylist.name)
                    .font(.title.bold())
                    .lineLimit(2)

                if !currentPlaylist.description.isEmpty {
                    Text(currentPlaylist.description)
                        .font(.system(size: 13))
                        .foregroundStyle(.secondary)
                        .lineLimit(3)
                }

                Text(String(format: "%d 首歌曲".localized, currentPlaylist.trackCount))
                    .font(.subheadline)
                    .foregroundStyle(.secondary)

                Spacer()

                HStack(spacing: 12) {
                    if !currentPlaylist.songs.isEmpty {
                        PlaybackActionBar(songs: currentPlaylist.songs, downloadHelpText: "下载此歌单中的全部歌曲到本地".localized)
                    } else {
                        Spacer()
                    }

                    Button {
                        newName = currentPlaylist.name
                        newDesc = currentPlaylist.description
                        showRenameSheet = true
                    } label: {
                        HStack(spacing: 4) {
                            Image(systemName: "pencil")
                            Text("编辑".localized)
                        }
                        .font(.system(size: 12, weight: .medium))
                        .padding(.horizontal, 14)
                        .padding(.vertical, 8)
                        .background(.quaternary, in: Capsule())
                        .foregroundStyle(.primary)
                    }
                    .buttonStyle(.plain)
                    .help("编辑歌单名称与描述".localized)

                    Button(role: .destructive) {
                        showDeleteConfirm = true
                    } label: {
                        Image(systemName: "trash")
                            .font(.system(size: 12))
                            .foregroundStyle(.red.opacity(0.85))
                            .frame(width: 32, height: 32)
                            .background(Color.red.opacity(0.1), in: Circle())
                    }
                    .buttonStyle(.plain)
                    .help("删除歌单".localized)
                }
                .padding(.bottom, 20)
            }
            .padding(.top, 8)
            .frame(height: 200)
        }
    }

    private var renameSheet: some View {
        VStack(spacing: 16) {
            Text("编辑歌单信息".localized)
                .font(.headline)

            VStack(alignment: .leading, spacing: 6) {
                Text("歌单名称".localized)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                TextField("歌单名称".localized, text: $newName)
                    .textFieldStyle(.roundedBorder)
            }

            VStack(alignment: .leading, spacing: 6) {
                Text("歌单描述 (可选)".localized)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                TextField("简短描述该歌单".localized, text: $newDesc)
                    .textFieldStyle(.roundedBorder)
            }

            HStack {
                Button("取消".localized) {
                    showRenameSheet = false
                }
                .keyboardShortcut(.cancelAction)

                Spacer()

                Button("保存".localized) {
                    playlistManager.renamePlaylist(id: playlistId, newName: newName, newDescription: newDesc)
                    showRenameSheet = false
                }
                .keyboardShortcut(.defaultAction)
                .buttonStyle(.borderedProminent)
                .tint(themeManager.accentColor)
                .disabled(newName.trimmingCharacters(in: .whitespaces).isEmpty)
            }
            .padding(.top, 8)
        }
        .padding(20)
        .frame(width: 340)
    }
}
