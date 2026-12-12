//
//  RadioDetailView.swift
//  glMusic
//
//  Created by go love on 10/31/26.
//

import SwiftUI
import os

struct RadioDetailView: View {
    let radioId: Int
    var onBack: (() -> Void)?
    @Environment(PlayerManager.self) private var player

    @State private var radio: APIDJRadio?
    @State private var programs: [APIDJProgram] = []
    @State private var isLoading = true
    @State private var isShowingFullDesc = false

    private var songs: [APISong] {
        programs.compactMap(\.asAPISong)
    }

    var body: some View {
        ZStack(alignment: .top) {


            // MARK: - 内容滚动区域
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {

                    if isLoading {
                        ProgressView("正在加载电台节目...".localized)
                            .frame(maxWidth: .infinity, minHeight: 220)
                    } else if programs.isEmpty {
                        VStack(spacing: 12) {
                            Image(systemName: "dot.radiowaves.left.and.right")
                                .font(.system(size: 40))
                                .foregroundStyle(.tertiary)
                            Text("暂无电台节目".localized)
                                .font(.headline)
                                .foregroundStyle(.secondary)
                        }
                        .frame(maxWidth: .infinity, minHeight: 220)
                    } else {
                        // 节目列表
                        LazyVStack(spacing: 0) {
                            ForEach(programs.indexed()) { item in
                                RadioProgramRow(
                                    program: item.element,
                                    index: item.index + 1,
                                    isPlaying: player.currentSong?.id == item.element.mainSong?.id,
                                    onPlay: {
                                        playProgram(at: item.index)
                                    }
                                )
                                .onTapGesture(count: 2) {
                                    playProgram(at: item.index)
                                }
                            }
                        }

                        // 电台简介与创作者信息
                        if let desc = radio?.displayDesc, !desc.isEmpty {
                            VStack(alignment: .leading, spacing: 10) {
                                Text("电台介绍".localized)
                                    .font(.headline)

                                Text(desc)
                                    .font(.system(size: 13))
                                    .foregroundStyle(.secondary)
                                    .lineLimit(isShowingFullDesc ? nil : 4)

                                Button((isShowingFullDesc ? "收起" : "更多").localized) {
                                    withAnimation(.easeInOut(duration: 0.15)) {
                                        isShowingFullDesc.toggle()
                                    }
                                }
                                .buttonStyle(.plain)
                                .font(.system(size: 12))
                                .foregroundStyle(.pink)
                            }
                            .padding(.horizontal, 24)
                            .padding(.top, 28)
                        }

//                        Spacer(minLength: 100)
                    }
                }
            }
            .safeAreaInset(edge: .top, spacing: 0) {
                // MARK: - 顶部常驻固定导航栏
                if let onBack = onBack {
                    VStack(spacing: 0) {
                        HStack(alignment: .top) {
                            topPinnedBar(onBack: onBack)
                            headerSection
                                .padding(.top, 12)
                            Spacer()
                        }

                        // 列表表头
                        HStack(spacing: 0) {
                            Text("#").frame(width: 36, alignment: .center)
                            Text("节目名称".localized).frame(maxWidth: .infinity, alignment: .leading)
                            Text("收听量".localized).frame(width: 120, alignment: .leading)
                            Image(systemName: "clock").frame(width: 70, alignment: .trailing)
                            Text("").frame(width: 60)
                        }
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(.secondary)
                        .padding(.horizontal, 24)
                        .padding(.bottom, 6)

//                        Divider().padding(.horizontal, 24)
                    }
                    .background(.ultraThinMaterial)
                    .zIndex(2)
                }
            }
        }

        .task { await loadData() }
    }

    // MARK: - Top Pinned Bar
    private func topPinnedBar(onBack: @escaping () -> Void) -> some View {
        Button(action: onBack) {
            HStack(spacing: 4) {
                Image(systemName: "chevron.left")
                    .font(.system(size: 14, weight: .semibold))
                Text("广播".localized)
                    .font(.system(size: 13, weight: .medium))
            }
            .foregroundStyle(.secondary)
            .padding(.horizontal, 10)
            .padding(.vertical, 6)
            .background(.ultraThinMaterial)
            .clipShape(Capsule())
            .shadow(color: .black.opacity(0.12), radius: 3, y: 1)
        }
        .buttonStyle(.plain)
        .padding(.leading, 24)
        .padding(.top, 8)
    }

    // MARK: - Header Section
    private var headerSection: some View {
        HStack(alignment: .top, spacing: 20) {
            // 电台封面
            CachedAsyncCoverView(
                urlString: radio?.displayCover ?? radio?.picUrl,
                placeholderIcon: "dot.radiowaves.left.and.right",
                targetSize: 140,
                cornerRadius: 12,
                cancelOnDisappear: true,
                fixedSize: true
            )
            .shadow(color: .black.opacity(0.2), radius: 8, y: 4)

            // 电台元信息
            VStack(alignment: .leading, spacing: 6) {
                // 分类徽标
                if let cat = radio?.category, !cat.isEmpty {
                    Text(cat)
                        .font(.system(size: 11, weight: .bold))
                        .foregroundStyle(.pink)
                        .textCase(.uppercase)
                }

                // 电台名称
                Text(radio?.name ?? "电台详情".localized)
                    .font(.system(size: 22, weight: .bold))
                    .lineLimit(1)

                // 主播与订阅量
                HStack(spacing: 8) {
                    if let djUser = radio?.djHost {
                        if let avatar = djUser.displayAvatar ?? djUser.avatarUrl {
                            CachedAsyncCoverView(
                                urlString: avatar,
                                placeholderIcon: "person.fill",
                                targetSize: 18,
                                cornerRadius: 9,
                                cancelOnDisappear: true,
                                fixedSize: true
                            )
                        }
                        Text(djUser.nickname ?? "主播".localized)
                            .font(.system(size: 12, weight: .medium))
                            .foregroundStyle(.secondary)
                    }

                    if let countText = radio?.displaySubCount, !countText.isEmpty {
                        Text("·")
                            .foregroundStyle(.tertiary)
                        Text(countText)
                            .font(.system(size: 12))
                            .foregroundStyle(.secondary)
                    }

                    if let pCount = radio?.programCount, pCount > 0 {
                        Text("·")
                            .foregroundStyle(.tertiary)
                        Text(String(format: "%d 期节目".localized, pCount))
                            .font(.system(size: 12))
                            .foregroundStyle(.secondary)
                    }
                }

                // 播放控制按钮群
                PlaybackActionBar(songs: songs, playTitle: "播放全部".localized)
                    .padding(.top, 4)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(.horizontal, 24)
        .padding(.bottom, 12)
    }

    // MARK: - Actions
    private func playProgram(at index: Int) {
        guard index >= 0 && index < songs.count else { return }
        player.playAll(songs, from: index)
    }

    private func loadData() async {
        isLoading = true
        do {
            async let detailFetch = NetworkManager.shared.djRadioDetail(rid: radioId)
            async let programsFetch = NetworkManager.shared.djRadioPrograms(rid: radioId, limit: 60)
            let (fetchedRadio, fetchedProgs) = try await (detailFetch, programsFetch)
            radio = fetchedRadio
            programs = fetchedProgs
        } catch {
            AppLogger.ui.error("加载电台详情失败: \(error.localizedDescription, privacy: .public)")
        }
        isLoading = false
    }
}

