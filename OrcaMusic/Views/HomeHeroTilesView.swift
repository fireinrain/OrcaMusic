//
//  HomeHeroTilesView.swift
//  OrcaMusic
//
//  Created by go love on 11/14/26.
//

import SwiftUI

struct HomeHeroTilesView: View {
    @Binding var selection: String?
    @Environment(PlayerManager.self) var player
    @Environment(ThemeManager.self) var themeManager

    @State var isHoveringFM = false
    @State var isHoveringDaily = false
    @State var isLoadingDaily = false
    @State var showTrashToast = false
    @State var trashToastText = ""

    var todayDayNumber: String { SharedFormatters.todayDayNumber }
    var todayWeekday: String { SharedFormatters.todayWeekday }

    var body: some View {
        HStack(alignment: .top, spacing: 16) {
            personalFMTile
                .frame(maxWidth: .infinity)
                .frame(height: 164)
            dailyRecommendTile
                .frame(maxWidth: .infinity)
                .frame(height: 164)
        }
        .frame(height: 164)
        .overlay(alignment: .top) {
            if showTrashToast {
                Text(trashToastText)
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(.white)
                    .padding(.horizontal, 14)
                    .padding(.vertical, 6)
                    .background(.black.opacity(0.8), in: Capsule())
                    .transition(.move(edge: .top).combined(with: .opacity))
                    .padding(.top, -8)
            }
        }
    }

    // MARK: - 私人 FM 专属磁贴

    private var personalFMTile: some View {
        ZStack {
            // 背景渐变与磨砂玻璃
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .fill(
                    LinearGradient(
                        colors: [
                            Color.purple.opacity(0.22),
                            Color.blue.opacity(0.12),
                            Color.black.opacity(0.2)
                        ],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    )
                )
                .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 16, style: .continuous)
                        .stroke(
                            LinearGradient(
                                colors: [
                                    .white.opacity(isHoveringFM ? 0.35 : 0.15),
                                    .white.opacity(0.05)
                                ],
                                startPoint: .topLeading,
                                endPoint: .bottomTrailing
                            ),
                            lineWidth: 1
                        )
                )

            VStack(alignment: .leading, spacing: 10) {
                // 顶部状态标识
                HStack {
                    HStack(spacing: 5) {
                        Image(systemName: "dot.radiowaves.left.and.right")
                            .font(.system(size: 11, weight: .bold))
                            .foregroundStyle(themeManager.accentColor)

                        Text("私人 FM".localized)
                            .font(.system(size: 11, weight: .bold))
                            .foregroundStyle(themeManager.accentColor)
                    }
                    .padding(.horizontal, 8)
                    .padding(.vertical, 3)
                    .background(themeManager.accentColor.opacity(0.15), in: Capsule())

                    Spacer()

                    if player.isPersonalFM && player.isPlaying {
                        Image(systemName: "waveform")
                            .font(.system(size: 13, weight: .bold))
                            .foregroundStyle(themeManager.accentColor)
                    }
                }

                // 中间信息 (点击直达私人 FM 独立沉浸界面)
                HStack(spacing: 12) {
                    if player.isPersonalFM, let current = player.currentSong {
                        // 正在播放的 FM 封面与信息
                        SongCoverThumbnailView(song: current, size: 50)
                            .frame(width: 50, height: 50)
                            .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                            .shadow(color: .black.opacity(0.25), radius: 6, y: 3)

                        VStack(alignment: .leading, spacing: 3) {
                            Text(current.name)
                                .font(.system(size: 14, weight: .semibold))
                                .lineLimit(1)
                            Text(current.displayArtist)
                                .font(.system(size: 12))
                                .foregroundStyle(.secondary)
                                .lineLimit(1)
                        }
                    } else {
                        // 默认 FM 封面标识
                        ZStack {
                            Circle()
                                .fill(
                                    LinearGradient(
                                        colors: [.purple, .indigo],
                                        startPoint: .topLeading,
                                        endPoint: .bottomTrailing
                                    )
                                )
                                .frame(width: 50, height: 50)
                                .shadow(color: .purple.opacity(0.35), radius: 6, y: 3)

                            Image(systemName: "radio.fill")
                                .font(.system(size: 22))
                                .foregroundStyle(.white)
                        }

                        VStack(alignment: .leading, spacing: 3) {
                            Text("私人音乐电台".localized)
                                .font(.system(size: 14, weight: .semibold))
                                .lineLimit(1)
                            Text("基于品味智能漫游 · 永不停止".localized)
                                .font(.system(size: 12))
                                .foregroundStyle(.secondary)
                                .lineLimit(1)
                        }
                    }

                    Spacer(minLength: 0)
                }
                .contentShape(Rectangle())
                .onTapGesture {
                    selection = "personalFm"
                }

                Spacer(minLength: 0)

                // 快捷手势与操作工具条
                HStack(spacing: 16) {
                    // 垃圾桶（不喜欢 / 不再推荐）
                    Button {
                        handleTrash()
                    } label: {
                        Image(systemName: "trash")
                            .font(.system(size: 14))
                            .foregroundStyle(.secondary)
                            .frame(width: 28, height: 28)
                            .background(Color.white.opacity(0.08), in: Circle())
                    }
                    .buttonStyle(.plain)
                    .focusable()
                    .help("不喜欢并从私人 FM 移除（不再推荐）".localized)

                    // 红心喜欢
                    if let song = player.currentSong {
                        Button {
                            player.toggleLike(for: song)
                        } label: {
                            Image(systemName: player.isLiked(song.id) ? "heart.fill" : "heart")
                                .font(.system(size: 14))
                                .foregroundStyle(player.isLiked(song.id) ? themeManager.accentColor : .secondary)
                                .frame(width: 28, height: 28)
                                .background(Color.white.opacity(0.08), in: Circle())
                        }
                        .buttonStyle(.plain)
                        .focusable()
                        .help((player.isLiked(song.id) ? "取消喜欢" : "喜欢这首歌").localized)
                    }

                    Spacer()

                    // 下一首
                    Button {
                        if player.isPersonalFM {
                            player.next()
                        } else {
                            player.startPersonalFM()
                        }
                    } label: {
                        Image(systemName: "forward.fill")
                            .font(.system(size: 14))
                            .foregroundStyle(.primary)
                            .frame(width: 28, height: 28)
                            .background(Color.white.opacity(0.08), in: Circle())
                    }
                    .buttonStyle(.plain)
                    .focusable()
                    .help("下一首".localized)

                    // 播放 / 暂停 主按键
                    Button {
                        if player.isPersonalFM {
                            player.togglePlay()
                        } else {
                            player.startPersonalFM()
                        }
                    } label: {
                        Image(systemName: (player.isPersonalFM && player.isPlaying) ? "pause.fill" : "play.fill")
                            .font(.system(size: 15, weight: .bold))
                            .foregroundStyle(.white)
                            .frame(width: 34, height: 34)
                            .background(themeManager.accentColor, in: Circle())
                            .shadow(color: themeManager.accentColor.opacity(0.4), radius: 6, y: 2)
                    }
                    .buttonStyle(.plain)
                    .focusable()
                    .help((player.isPersonalFM && player.isPlaying ? "暂停" : "播放私人 FM").localized)
                }
            }
            .padding(14)
        }
        .frame(height: 164)
        .onHover { isHovered in
            withAnimation(.easeInOut(duration: 0.18)) {
                isHoveringFM = isHovered
            }
        }
    }

    // MARK: - Actions

    private func handleTrash() {
        if let current = player.currentSong {
            trashToastText = String(format: "已移至垃圾桶，将减少此类推荐".localized, current.name)
        } else {
            trashToastText = "已移至垃圾桶，将减少此类推荐".localized
        }
        withAnimation(.spring(response: 0.3, dampingFraction: 0.7)) {
            showTrashToast = true
        }
        player.trashCurrentFMSong()

        DispatchQueue.main.asyncAfter(deadline: .now() + 2.5) {
            withAnimation(.easeInOut(duration: 0.25)) {
                showTrashToast = false
            }
        }
    }

}
