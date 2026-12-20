//
//  DownloadedSongsEmptyView.swift
//  OrcaMusic
//

import SwiftUI

struct DownloadedSongsEmptyView: View {
    @Environment(DownloadManager.self) private var downloadManager
    @Environment(ThemeManager.self) private var themeManager

    var body: some View {
        VStack(spacing: 16) {
            Image(systemName: "music.note.house")
                .font(.system(size: 60))
                .foregroundStyle(.tertiary)

            Text("暂无本地与下载歌曲".localized)
                .font(.title2.bold())

            Text("点击下方按钮选择音频文件，或直接将音频文件/文件夹拖拽至此窗口".localized)
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .frame(maxWidth: 380)

            Button {
                downloadManager.openFilePickerToImport()
            } label: {
                HStack(spacing: 6) {
                    Image(systemName: "plus.circle.fill")
                        .font(.system(size: 13))
                    Text("导入本地歌曲".localized)
                        .font(.system(size: 13, weight: .semibold))
                }
                .padding(.horizontal, 22)
                .padding(.vertical, 10)
                .background(themeManager.accentColor, in: Capsule())
                .foregroundStyle(.white)
            }
            .buttonStyle(.plain)
            .padding(.top, 8)
        }
    }
}
