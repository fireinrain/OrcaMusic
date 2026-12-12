//
//  RadioView.swift
//  glMusic
//
//  Created by go love on 10/29/26.
//

import SwiftUI
import os

struct RadioView: View {
    @Binding var selection: String?
    @Environment(PlayerManager.self) private var player

    @State private var banners: [APIDJBanner] = []
    @State private var recommendedRadios: [APIDJRadio] = []
    @State private var topPrograms: [APIDJToplistItem] = []
    @State private var categories: [APIDJCategory] = []
    @State private var selectedCategoryId: Int?  // nil = 热门推荐
    @State private var categoryRadios: [APIDJRadio] = []

    @State private var isLoading = true
    @State private var isLoadingCategory = false
    @State private var errorMsg: String?

    init(selection: Binding<String?>? = nil) {
        self._selection = selection ?? .constant("radio")
    }

    private let programColumns = [
        GridItem(.flexible(), spacing: 16),
        GridItem(.flexible(), spacing: 16)
    ]

    private let radioGridColumns = [
        GridItem(.adaptive(minimum: 160, maximum: 190), spacing: 20)
    ]

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 32) {
                // MARK: - 页面标题
                VStack(alignment: .leading, spacing: 6) {
                    Text("广播".localized)
                        .font(.system(size: 32, weight: .bold))

                    Text("全天候精选电台、深度对谈与精彩播客".localized)
                        .font(.system(size: 14))
                        .foregroundStyle(.secondary)
                }
                .padding(.horizontal, 28)
                .padding(.top, 16)

                if isLoading {
                    ProgressView("正在调频广播频道...".localized)
                        .frame(maxWidth: .infinity, minHeight: 260)
                } else if let err = errorMsg {
                    errorView(err)
                } else {
                    // MARK: - 1. 焦点电台横幅 (Apple Music 顶部精选大卡片)
                    if !banners.isEmpty {
                        ScrollView(.horizontal, showsIndicators: false) {
                            HStack(spacing: 20) {
                                ForEach(banners) { banner in
                                    RadioBannerCard(banner: banner) {
                                        playBannerProgram(banner)
                                    }
                                }
                            }
                            .padding(.horizontal, 28)
                        }
                    }

                    // MARK: - 2. 精选电台推荐 (横向滑动卡片)
                    if !recommendedRadios.isEmpty {
                        VStack(alignment: .leading, spacing: 14) {
                            sectionHeader("热门电台推荐".localized)
                            ScrollView(.horizontal, showsIndicators: false) {
                                HStack(spacing: 18) {
                                    ForEach(recommendedRadios) { radio in
                                        RadioStationCard(radio: radio) {
                                            selection = "radio_\(radio.id)"
                                        } onQuickPlay: {
                                            quickPlayRadio(radio)
                                        }
                                    }
                                }
                                .padding(.horizontal, 28)
                            }
                        }
                    }

                    // MARK: - 3. 热门广播节目 (双列 Apple Music 速递排版)
                    if !topPrograms.isEmpty {
                        VStack(alignment: .leading, spacing: 14) {
                            sectionHeader("热门广播节目".localized)
                            LazyVGrid(columns: programColumns, spacing: 8) {
                                ForEach(topPrograms.prefix(8).indexed()) { indexedItem in
                                    let idx = indexedItem.index
                                    let item = indexedItem.element
                                    RadioTopProgramRow(
                                        program: item.program,
                                        rank: idx + 1,
                                        isPlaying: player.currentSong?.id == item.program.mainSong?.id,
                                        onPlay: {
                                            if let song = item.program.asAPISong {
                                                player.play(song)
                                            }
                                        }
                                    )
                                }
                            }
                            .padding(.horizontal, 28)
                        }
                    }

                    // MARK: - 4. 分类探索与电台网格
                    VStack(alignment: .leading, spacing: 16) {
                        sectionHeader("分类探索".localized)

                        // 分类切换胶囊
                        if !categories.isEmpty {
                            ScrollView(.horizontal, showsIndicators: false) {
                                HStack(spacing: 10) {
                                    categoryPill(title: "热门推荐".localized, isSelected: selectedCategoryId == nil) {
                                        selectCategory(nil)
                                    }

                                    ForEach(categories) { cat in
                                        categoryPill(title: cat.name, isSelected: selectedCategoryId == cat.id) {
                                            selectCategory(cat.id)
                                        }
                                    }
                                }
                                .padding(.horizontal, 28)
                            }
                        }

                        // 分类下的电台网格
                        if isLoadingCategory {
                            ProgressView()
                                .frame(maxWidth: .infinity, minHeight: 160)
                        } else {
                            let radiosToShow = selectedCategoryId == nil
                                ? Array(recommendedRadios.dropFirst(4))
                                : categoryRadios
                            if !radiosToShow.isEmpty {
                                LazyVGrid(columns: radioGridColumns, spacing: 22) {
                                    ForEach(radiosToShow) { radio in
                                        RadioStationCard(radio: radio) {
                                            selection = "radio_\(radio.id)"
                                        } onQuickPlay: {
                                            quickPlayRadio(radio)
                                        }
                                    }
                                }
                                .padding(.horizontal, 28)
                            } else {
                                Text("该分类下暂无电台".localized)
                                    .font(.subheadline)
                                    .foregroundStyle(.secondary)
                                    .padding(.horizontal, 28)
                                    .frame(maxWidth: .infinity, alignment: .leading)
                            }
                        }
                    }
                }

                Spacer(minLength: 90)
            }
        }
        .task { await loadData() }
    }

    // MARK: - Helpers

    private func sectionHeader(_ title: String) -> some View {
        Text(title)
            .font(.system(size: 20, weight: .bold))
            .padding(.horizontal, 28)
    }

    private func categoryPill(title: String, isSelected: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .font(.system(size: 13, weight: isSelected ? .semibold : .regular))
                .foregroundStyle(isSelected ? .white : .primary)
                .padding(.horizontal, 14)
                .padding(.vertical, 7)
                .background(isSelected ? Color.pink : Color.secondary.opacity(0.12))
                .clipShape(Capsule())
        }
        .buttonStyle(.plain)
    }

    private func errorView(_ msg: String) -> some View {
        VStack(spacing: 14) {
            Image(systemName: "dot.radiowaves.left.and.right")
                .font(.system(size: 40))
                .foregroundStyle(.tertiary)
            Text(msg)
                .font(.headline)
                .foregroundStyle(.secondary)
            Button("重新加载".localized) { Task { await loadData() } }
                .buttonStyle(.bordered)
        }
        .frame(maxWidth: .infinity, minHeight: 260)
    }

    // MARK: - Data Loading

    private func loadData() async {
        isLoading = true
        errorMsg = nil
        do {
            async let bannersTask = NetworkManager.shared.djBanners()
            async let radiosTask = NetworkManager.shared.djRecommend()
            async let toplistTask = NetworkManager.shared.djProgramToplist(limit: 10)
            async let categoriesTask = NetworkManager.shared.djCategories()

            let (fetchedBanners, fetchedRadios, fetchedTop, fetchedCats) = try await (
                bannersTask,
                radiosTask,
                toplistTask,
                categoriesTask
            )
            banners = fetchedBanners
            recommendedRadios = fetchedRadios
            topPrograms = fetchedTop
            categories = fetchedCats
        } catch {
            errorMsg = "无法连接到广播服务\n请确认 127.0.0.1:3000 已启动".localized
            AppLogger.ui.error("RadioView 加载失败: \(error.localizedDescription, privacy: .public)")
        }
        isLoading = false
    }

    private func selectCategory(_ catId: Int?) {
        guard selectedCategoryId != catId else { return }
        selectedCategoryId = catId

        if let catId = catId {
            isLoadingCategory = true
            Task {
                do {
                    let radios = try await NetworkManager.shared.djRadiosByCategory(typeId: catId)
                    await MainActor.run {
                        categoryRadios = radios
                        isLoadingCategory = false
                    }
                } catch {
                    AppLogger.ui.error("加载分类电台失败: \(error.localizedDescription, privacy: .public)")
                    await MainActor.run { isLoadingCategory = false }
                }
            }
        }
    }

    // MARK: - Audio Playback

    private func playBannerProgram(_ banner: APIDJBanner) {
        guard let programId = banner.targetId, programId > 0 else { return }
        Task {
            do {
                if let program = try await NetworkManager.shared.djProgramDetail(id: programId),
                   let song = program.asAPISong {
                    await MainActor.run {
                        player.play(song)
                    }
                }
            } catch {
                AppLogger.ui.error("播放 Banner 电台节目失败: \(error.localizedDescription, privacy: .public)")
            }
        }
    }

    private func quickPlayRadio(_ radio: APIDJRadio) {
        Task {
            do {
                let progs = try await NetworkManager.shared.djRadioPrograms(rid: radio.id, limit: 30)
                let songs = progs.compactMap(\.asAPISong)
                if !songs.isEmpty {
                    await MainActor.run {
                        player.playAll(songs, from: 0)
                    }
                }
            } catch {
                AppLogger.ui.error("快速播放电台失败: \(error.localizedDescription, privacy: .public)")
            }
        }
    }
}
