//
//  DownloadButton.swift
//  OrcaMusic
//
//  Created by go love on 10/29/26.
//

import SwiftUI

struct DownloadButton: View {
    let song: APISong
    var iconSize: CGFloat = 12
    var hasContextMenu: Bool = false
    @Environment(ThemeManager.self) private var themeManager
    private var downloadManager: DownloadManager { DownloadManager.shared }

    var body: some View {
        // 离散状态门控：仅检查 Set 成员关系，绝不在此处读取 activeDownloads/downloadErrors，
        // 避免下载进度每 200ms 刷新导致非下载行全列表级联重绘。
        let isDownloaded = downloadManager.isDownloaded(song.id)
        let isDownloading = !isDownloaded && downloadManager.isDownloading(song.id)
        let isFailed = !isDownloaded && !isDownloading && downloadManager.isFailed(song.id)

        Button {
            if isDownloaded {
                downloadManager.revealInFinder(song.id)
            } else if !isDownloading {
                downloadManager.downloadSong(song)
            }
        } label: {
            Group {
                if isDownloaded {
                    Image(systemName: "arrow.down.circle.fill")
                        .font(.system(size: iconSize))
                        .foregroundStyle(themeManager.accentColor)
                        .help("已下载，支持离线播放 (右键更多操作)".localized)
                } else if isDownloading {
                    ActiveDownloadProgressView(songId: song.id, iconSize: iconSize)
                } else if isFailed {
                    FailedDownloadIconView(songId: song.id, iconSize: iconSize)
                } else {
                    Image(systemName: "arrow.down.circle")
                        .font(.system(size: iconSize))
                        .foregroundStyle(.secondary)
                        .help("下载此歌曲到本地".localized)
                }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .modifier(OptionalContextMenuModifier(hasContextMenu: hasContextMenu, song: song))
    }
}

private struct ActiveDownloadProgressView: View {
    let songId: Int
    let iconSize: CGFloat
    private var downloadManager: DownloadManager { DownloadManager.shared }

    var body: some View {
        if let progress = downloadManager.activeDownloads[songId] {
            ZStack {
                ProgressView()
                    .controlSize(.mini)
            }
            .frame(width: iconSize + 4, height: iconSize + 4)
            .help("正在下载: %d%%".localized(with: Int(progress * 100)))
        } else {
            ProgressView()
                .controlSize(.mini)
                .frame(width: iconSize + 4, height: iconSize + 4)
                .help("准备下载中...".localized)
        }
    }
}

private struct FailedDownloadIconView: View {
    let songId: Int
    let iconSize: CGFloat
    private var downloadManager: DownloadManager { DownloadManager.shared }

    var body: some View {
        let err = downloadManager.downloadErrors[songId] ?? ""
        Image(systemName: "exclamationmark.circle")
            .font(.system(size: iconSize))
            .foregroundStyle(.red)
            .help("下载失败: %@ (点击重试)".localized(with: err))
    }
}

private struct OptionalContextMenuModifier: ViewModifier {
    let hasContextMenu: Bool
    let song: APISong

    @ViewBuilder
    func body(content: Content) -> some View {
        if hasContextMenu {
            content.contextMenu {
                if DownloadManager.shared.isDownloaded(song.id) {
                    Button {
                        DownloadManager.shared.revealInFinder(song.id)
                    } label: {
                        Label("在访达中显示".localized, systemImage: "folder")
                    }

                    Button {
                        DownloadManager.shared.deleteDownload(song.id)
                        DownloadManager.shared.downloadSong(song)
                    } label: {
                        Label("重新下载".localized, systemImage: "arrow.clockwise")
                    }

                    Divider()

                    Button(role: .destructive) {
                        DownloadManager.shared.deleteDownload(song.id)
                    } label: {
                        Label("删除已下载文件".localized, systemImage: "trash")
                    }
                } else if DownloadManager.shared.isDownloading(song.id) {
                    Button {
                        DownloadManager.shared.cancelDownload(song.id)
                    } label: {
                        Label("取消下载".localized, systemImage: "xmark.circle")
                    }
                } else {
                    Button {
                        DownloadManager.shared.downloadSong(song)
                    } label: {
                        Label("下载此歌曲".localized, systemImage: "arrow.down.circle")
                    }
                }
            }
        } else {
            content
        }
    }
}
