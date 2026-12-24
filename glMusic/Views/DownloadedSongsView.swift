//
//  DownloadedSongsView.swift
//  glMusic
//
//  Created by go love on 10/29/26.
//

import SwiftUI

struct DownloadedSongsView: View {
    @Environment(PlayerManager.self) private var player
    @Environment(ThemeManager.self) private var themeManager
    @State private var downloadManager = DownloadManager.shared
    @State private var searchText: String = ""
    @State private var showClearConfirm: Bool = false
    @State private var filterMode: FilterMode = .all
    @State private var isDragTargeted: Bool = false
    @State private var tableWidth: CGFloat = 0

    enum FilterMode: String, CaseIterable, Identifiable {
        case all = "全部"
        case local = "本地导入"
        case downloaded = "已下载"
        var id: String { rawValue }
        var displayName: String { rawValue.localized }
    }

    private func computeFilteredSongs() -> [DownloadedSong] {
        var list = downloadManager.downloadedSongs
        switch filterMode {
        case .all: break
        case .local: list = list.filter(\.isLocal)
        case .downloaded: list = list.filter { !$0.isLocal }
        }

        let query = searchText.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !query.isEmpty else { return list }
        return list.filter {
            $0.name.lowercased().contains(query) ||
            $0.artist.lowercased().contains(query) ||
            $0.album.lowercased().contains(query)
        }
    }

    var body: some View {
        let currentFiltered = computeFilteredSongs()
        let apiSongs = currentFiltered.map(\.asAPISong)

        VStack(alignment: .leading, spacing: 0) {
            headerSection(apiSongs: apiSongs)
                .padding(.horizontal, 24)
                .padding(.top, 16)
                .padding(.bottom, 12)

            if let statusMsg = downloadManager.importStatusMessage {
                HStack(spacing: 8) {
                    if downloadManager.isImporting {
                        ProgressView().controlSize(.small)
                    } else {
                        Image(systemName: "checkmark.circle.fill").foregroundStyle(.green)
                    }
                    Text(statusMsg).font(.system(size: 12, weight: .medium))
                    Spacer()
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 8)
                .background(themeManager.tintColor, in: RoundedRectangle(cornerRadius: 8))
                .padding(.horizontal, 24)
                .padding(.bottom, 10)
                .transition(.opacity.combined(with: .move(edge: .top)))
            }

            if downloadManager.downloadedSongs.isEmpty {
                DownloadedSongsEmptyView()
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                tableHeaderView
                    .tableHeaderFrame(measuredWidth: tableWidth, height: 30)

                ScrollView {
                    LazyVStack(spacing: 0) {
                        ForEach(currentFiltered.indexed()) { item in
                            DownloadedSongRow(
                                song: item.element,
                                index: item.index + 1,
                                onPlay: { player.playAll(apiSongs, from: item.index) }
                            )
                            .onTapGesture {
                                player.playAll(apiSongs, from: item.index)
                            }
                        }
                    }
                    .measureTableWidth($tableWidth) 
                    .padding(.bottom, 90)
                }
            }
        }
        .task { await downloadManager.backfillArtistAlbumIds() }
        .dropDestination(for: URL.self) { urls, _ in
            guard !urls.isEmpty else { return false }
            Task { await downloadManager.importLocalSongs(from: urls) }
            return true
        } isTargeted: { targeted in
            withAnimation(.easeInOut(duration: 0.15)) { isDragTargeted = targeted }
        }
        .overlay {
            if isDragTargeted {
                RoundedRectangle(cornerRadius: 12)
                    .strokeBorder(themeManager.accentColor, style: StrokeStyle(lineWidth: 2, dash: [8, 4]))
                    .background(themeManager.accentColor.opacity(0.08))
                    .padding(16)
                    .overlay {
                        VStack(spacing: 8) {
                            Image(systemName: "arrow.down.doc.fill")
                                .font(.system(size: 44))
                                .foregroundStyle(themeManager.accentColor)
                            Text("松开以导入本地音频文件到资料库".localized)
                                .font(.system(size: 15, weight: .semibold))
                                .foregroundStyle(.primary)
                            Text("支持 MP3、FLAC、M4A、WAV、AAC、AIFF、OGG 及伴生 LRC 歌词".localized)
                                .font(.system(size: 12))
                                .foregroundStyle(.secondary)
                        }
                    }
                    .allowsHitTesting(false)
            }
        }
        .confirmationDialog(
            "确认清空所有已下载歌曲？".localized,
            isPresented: $showClearConfirm,
            titleVisibility: .visible
        ) {
            Button("清空全部下载文件".localized, role: .destructive) {
                downloadManager.clearAllDownloads()
            }
            Button("取消".localized, role: .cancel) {}
        } message: {
            Text("将从本地磁盘删除全部已下载与已导入的音频、封面和歌词文件。".localized)
        }
        .environment(downloadManager)
    }

    private func headerSection(apiSongs: [APISong]) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .center) {
                HStack(spacing: 10) {
                    Image(systemName: "arrow.down.circle.fill")
                        .font(.system(size: 26))
                        .foregroundStyle(themeManager.accentColor)
                    Text("本地与下载".localized)
                        .font(.largeTitle.bold())
                }

                Spacer()

                if !downloadManager.downloadedSongs.isEmpty {
                    InlineSearchField(placeholder: "在歌曲中搜索...".localized, text: $searchText, width: 220)
                }
            }

            HStack(spacing: 12) {
                if !downloadManager.downloadedSongs.isEmpty {
                    PlaybackActionBar(songs: apiSongs, playTitle: "全部播放".localized, showDownloadAll: false)
                }

                Button {
                    downloadManager.openFilePickerToImport()
                } label: {
                    HStack(spacing: 5) {
                        Image(systemName: "plus.circle.fill").font(.system(size: 12))
                        Text("导入本地歌曲".localized).font(.system(size: 13, weight: .medium))
                    }
                    .padding(.horizontal, 14)
                    .padding(.vertical, 7)
                    .background(themeManager.tintColor, in: Capsule())
                    .foregroundStyle(themeManager.accentColor)
                }
                .buttonStyle(.plain)
                .keyboardShortcut("o", modifiers: [.command])
                .help("选择本地音频文件或文件夹导入资料库 (支持拖拽，快捷键 ⌘O)".localized)

                if !downloadManager.downloadedSongs.isEmpty {
                    Button {
                        downloadManager.openDownloadsFolder()
                    } label: {
                        HStack(spacing: 5) {
                            Image(systemName: "folder").font(.system(size: 12))
                            Text("在访达中显示文件夹".localized).font(.system(size: 12, weight: .medium))
                        }
                        .padding(.horizontal, 12)
                        .padding(.vertical, 6)
                        .background(.quaternary.opacity(0.7), in: Capsule())
                    }
                    .buttonStyle(.plain)
                    .help("打开本地保存目录".localized)
                }

                Spacer()

                if !downloadManager.downloadedSongs.isEmpty {
                    if downloadManager.localImportedCount > 0 && downloadManager.remoteDownloadedCount > 0 {
                        HStack(spacing: 4) {
                            ForEach(FilterMode.allCases) { mode in
                                let count = countFor(mode)
                                Button {
                                    filterMode = mode
                                } label: {
                                    Text("\(mode.displayName) (\(count))")
                                        .font(.system(size: 11, weight: filterMode == mode ? .semibold : .regular))
                                        .padding(.horizontal, 10)
                                        .padding(.vertical, 5)
                                        .background(
                                            filterMode == mode ? themeManager.tintColor : Color.clear,
                                            in: Capsule()
                                        )
                                        .foregroundStyle(filterMode == mode ? themeManager.accentColor : .secondary)
                                }
                                .buttonStyle(.plain)
                            }
                        }
                    }

                    HStack(spacing: 10) {
                        let countText = String(
                            format: "%d 首 · %@".localized,
                            downloadManager.downloadedSongs.count,
                            downloadManager.totalDiskSpaceText
                        )
                        Text(countText)
                            .font(.system(size: 12))
                            .foregroundStyle(.secondary)

                        Button {
                            showClearConfirm = true
                        } label: {
                            Image(systemName: "trash")
                                .font(.system(size: 12))
                                .foregroundStyle(.secondary)
                        }
                        .buttonStyle(.plain)
                        .help("清空全部歌曲".localized)
                    }
                }
            }
        }
    }

    private func countFor(_ mode: FilterMode) -> Int {
        switch mode {
        case .all: return downloadManager.downloadedSongs.count
        case .local: return downloadManager.localImportedCount
        case .downloaded: return downloadManager.remoteDownloadedCount
        }
    }

    private var tableHeaderView: some View {
        VStack(spacing: 0) {
        GeometryReader { geo in
            let cols = SongTableLayout.columns(totalWidth: geo.size.width, horizontalPadding: 24, trailingWidth: 280)
            HStack(spacing: 0) {
                Text("#").frame(width: 36, alignment: .center)
                Text("标题".localized).frame(width: cols.title, alignment: .leading)
                Text("艺人".localized).frame(width: cols.artist, alignment: .leading)
                Text("专辑".localized).frame(width: cols.album, alignment: .leading)
                Text("喜欢".localized).frame(width: SongTableLayout.likeWidth, alignment: .leading)
                Text("大小".localized).frame(width: 80, alignment: .leading)
                Image(systemName: "clock").frame(width: 60, alignment: .trailing)
                Text("操作".localized).frame(width: 70, alignment: .center)
            }
            .padding(.horizontal, 24)
        }
        .frame(height: 16)
        .font(.system(size: 11, weight: .medium))
        .foregroundStyle(.secondary)
        .padding(.top, 8)
        .padding(.bottom, 6)
        } 
    } 
}

#Preview {
    DownloadedSongsView()
        .environment(PlayerManager())
        .environment(ThemeManager.shared)
        .environment(LanguageManager.shared)
        .environment(DownloadManager.shared)
}
