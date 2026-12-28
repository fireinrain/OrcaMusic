//
//  Sidebar.swift
//  OrcaMusic
//
//  Created by go love on 10/7/26.
//

import SwiftUI
import AppKit
import os

struct Sidebar: View {
    let items = SideBar.items
    @Binding var selection: String?
    @Environment(PlayerManager.self) private var player
    @Environment(ThemeManager.self) private var themeManager
    @State private var userProfile: UserProfile?
    @State private var showLogin = false
    @State private var userPlaylists: [APIPlaylist] = []  // 用户创建的歌单
    @State private var subscribedPlaylists: [APIPlaylist] = []  // 收藏的歌单
    private var customPlaylistManager = CustomPlaylistManager.shared
    @State private var historyManager = HistoryManager.shared
    @State private var downloadManager = DownloadManager.shared
    @State private var showCreatePlaylistSheet = false
    @State private var newPlaylistName = ""
    @State private var newPlaylistDesc = ""

    init(selection: Binding<String?>) {
        self._selection = selection
    }

    var body: some View {
        VStack(spacing: 0) {
            // 自定义行：系统 List 选中色是系统强调色，改不了，选中背景直接用主题色
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 2) {
                    ForEach(items) { item in
                        if let children = item.children {
                            sectionHeader(item.name.localized)
                            ForEach(children) { child in
                                sidebarRow(id: child.id, title: child.name.localized,
                                           systemImage: child.systemImage, count: libraryCount(for: child.id))
                            }
                        } else {
                            sidebarRow(id: item.id, title: item.name.localized,
                                       systemImage: item.systemImage, count: nil)
                        }
                    }

                    // MARK: - 自建歌单
                    HStack {
                        Text("本地歌单".localized)
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundStyle(.secondary)
                        Spacer()
                        Button {
                            newPlaylistName = ""
                            newPlaylistDesc = ""
                            showCreatePlaylistSheet = true
                        } label: {
                            Image(systemName: "plus")
                                .font(.system(size: 11, weight: .bold))
                                .foregroundStyle(.secondary)
                        }
                        .buttonStyle(.plain)
                        .help("新建本地歌单".localized)
                    }
                    .padding(.horizontal, 8)
                    .padding(.top, 14)
                    .padding(.bottom, 4)

                    ForEach(customPlaylistManager.playlists) { playlist in
                        sidebarRow(id: "playlist_custom_\(playlist.id)", title: playlist.name,
                                   systemImage: "music.note.list", count: nil, coverUrl: playlist.coverUrl)
                            .contextMenu {
                                Button(role: .destructive) {
                                    if selection == "playlist_custom_\(playlist.id)" {
                                        selection = "home"
                                    }
                                    customPlaylistManager.deletePlaylist(id: playlist.id)
                                } label: {
                                    Label("删除歌单".localized, systemImage: "trash")
                                }
                            }
                    }

                    playlistSection(title: "网络歌单".localized, playlists: userPlaylists)
                    playlistSection(title: "网络收藏歌单".localized, playlists: subscribedPlaylists)
                }
                .padding(.horizontal, 8)
                .padding(.top, 36)
                .padding(.bottom, 8)
            }
            .safeAreaInset(edge: .bottom, spacing: 0) {
                userFooter
            }
        }
        .toolbar(removing: .sidebarToggle)
        .sheet(isPresented: $showLogin) {
            LoginView { profile in
                userProfile = profile
                // 登录成功后立即加载歌单
                Task { await loadUserPlaylists(uid: profile.userId) }
            }
        }
        .sheet(isPresented: $showCreatePlaylistSheet) {
            VStack(spacing: 16) {
                Text("新建歌单".localized)
                    .font(.headline)

                VStack(alignment: .leading, spacing: 6) {
                    Text("歌单名称".localized)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    TextField("例如：我的最爱、工作沉浸...".localized, text: $newPlaylistName)
                        .textFieldStyle(.roundedBorder)
                }

                VStack(alignment: .leading, spacing: 6) {
                    Text("歌单描述 (可选)".localized)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    TextField("简要描述歌单主题".localized, text: $newPlaylistDesc)
                        .textFieldStyle(.roundedBorder)
                }

                HStack {
                    Button("取消".localized) {
                        showCreatePlaylistSheet = false
                    }
                    .keyboardShortcut(.cancelAction)

                    Spacer()

                    Button("创建".localized) {
                        let playlist = customPlaylistManager.createPlaylist(
                            name: newPlaylistName,
                            description: newPlaylistDesc
                        )
                        selection = "playlist_custom_\(playlist.id)"
                        showCreatePlaylistSheet = false
                    }
                    .keyboardShortcut(.defaultAction)
                    .buttonStyle(.borderedProminent)
                    .tint(themeManager.accentColor)
                    .disabled(newPlaylistName.trimmingCharacters(in: .whitespaces).isEmpty)
                }
                .padding(.top, 8)
            }
            .padding(20)
            .frame(width: 320)
        }
        .task { await checkLoginStatus() }
        .onChange(of: showLogin) {
            if !showLogin && userProfile == nil && NetworkManager.shared.isLoggedIn {
                Task { await checkLoginStatus() }
            }
        }
    }

    private func libraryCount(for id: String) -> Int? {
        switch id {
        case "history": return historyManager.historyItems.count
        case "liked": return player.likedSongIds.count
        case "downloaded": return downloadManager.downloadedSongs.count
        default: return nil
        }
    }

    private func sectionHeader(_ title: String) -> some View {
        Text(title)
            .font(.system(size: 11, weight: .semibold))
            .foregroundStyle(.secondary)
            .padding(.horizontal, 8)
            .padding(.top, 14)
            .padding(.bottom, 4)
    }

    private func sidebarRow(id: String, title: String, systemImage: String?, count: Int?, coverUrl: String? = nil) -> some View {
        let isSelected = selection == id
        return Button {
            selection = id
        } label: {
            HStack(spacing: 8) {
                if let coverUrl, !coverUrl.isEmpty {
                    CachedAsyncCoverView(
                        urlString: coverUrl,
                        placeholderIcon: "music.note.list",
                        targetSize: 20,
                        cornerRadius: 3
                    )
                    .frame(width: 20, height: 20)
                } else {
                    Image(systemName: systemImage ?? "circle")
                        .foregroundStyle(isSelected ? Color.white : themeManager.accentColor)
                        .frame(width: 20)
                }
                Text(title)
                    .lineLimit(1)
                    .foregroundStyle(isSelected ? Color.white : Color.primary)
                Spacer()
                if let count {
                    Text("\(count)")
                        .font(.system(size: 11))
                        .monospacedDigit()
                        .foregroundStyle(isSelected ? Color.white.opacity(0.85) : Color.secondary)
                }
            }
            .padding(.horizontal, 8)
            .frame(height: 32)
            .background(
                RoundedRectangle(cornerRadius: 6)
                    .fill(isSelected ? themeManager.accentColor : Color.clear)
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    @ViewBuilder
    private func playlistSection(title: String, playlists: [APIPlaylist]) -> some View {
        if !playlists.isEmpty {
            sectionHeader(title)
            ForEach(playlists) { playlist in
                sidebarRow(id: "playlist_\(playlist.id)", title: playlist.name,
                           systemImage: "music.note.list", count: nil, coverUrl: playlist.displayCover)
            }
        }
    }

    // MARK: - Bottom User Area

    private var userFooter: some View {
        VStack(spacing: 8) {
            Divider()
                .opacity(0.4)
                .padding(.horizontal, -2)

            // 用户信息卡片
            userProfileCard

            // 快捷工具栏（语言、主题与音源设置）
            HStack(spacing: 6) {
                LanguagePickerButton()
                ThemePickerButton()
                AudioSourceSettingsFooterButton()
            }
        }
        .padding(.horizontal, 10)
        .padding(.top, 6)
        .padding(.bottom, 10)
        .background(.ultraThinMaterial)
    }

    @ViewBuilder
    private var userProfileCard: some View {
        if let profile = userProfile {
            // 已登录：显示头像 + 昵称 + 网易云标签 + 退出按钮
            HStack(spacing: 8) {
                CachedAsyncCoverView(
                    urlString: profile.displayAvatar ?? profile.avatarUrl?.httpsURL,
                    placeholderIcon: "person.crop.circle.fill",
                    targetSize: 30,
                    cornerRadius: 15,
                    cancelOnDisappear: true,
                    fixedSize: true
                )
                .overlay(
                    Circle().stroke(Color.primary.opacity(0.1), lineWidth: 0.5)
                )

                VStack(alignment: .leading, spacing: 1) {
                    Text(profile.nickname ?? "用户".localized)
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(.primary)
                        .lineLimit(1)

                    Text("网易云音乐".localized)
                        .font(.system(size: 10))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }

                Spacer(minLength: 4)

                // 退出登录按钮
                Button {
                    NetworkManager.shared.logout()
                    userProfile = nil
                    userPlaylists = []
                    subscribedPlaylists = []
                    player.restoreLocalLikedIds()
                } label: {
                    Image(systemName: "rectangle.portrait.and.arrow.right")
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                        .frame(width: 24, height: 24)
                        .background(Color.primary.opacity(0.04), in: Circle())
                }
                .buttonStyle(.plain)
                .help("退出登录".localized)
            }
            .padding(.horizontal, 6)
            .padding(.vertical, 4)
        } else {
            // 未登录：整行卡片式点击登录
            Button {
                showLogin = true
            } label: {
                HStack(spacing: 9) {
                    Circle()
                        .fill(Color.primary.opacity(0.06))
                        .frame(width: 30, height: 30)
                        .overlay(
                            Image(systemName: "person.crop.circle")
                                .font(.system(size: 16))
                                .foregroundStyle(.secondary)
                        )

                    VStack(alignment: .leading, spacing: 1) {
                        Text("登录网易云".localized)
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundStyle(.primary)

                        Text("同步歌单与收藏".localized)
                            .font(.system(size: 10))
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    }

                    Spacer(minLength: 4)

                    Image(systemName: "chevron.right")
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundStyle(.tertiary)
                }
                .padding(.horizontal, 8)
                .padding(.vertical, 6)
                .background(
                    RoundedRectangle(cornerRadius: 8)
                        .fill(Color.primary.opacity(0.03))
                )
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
        }
    }

    private func checkLoginStatus() async {
        guard NetworkManager.shared.isLoggedIn else {
            userProfile = nil
            userPlaylists = []
            subscribedPlaylists = []
            return
        }
        do {
            if let profile = try await NetworkManager.shared.loginStatus() {
                userProfile = profile
                await loadUserPlaylists(uid: profile.userId)
                if let uid = profile.userId {
                    await player.loadLikedSongs(uid: uid)
                }
            }
        } catch {
            AppLogger.network.error("检查登录状态失败: \(error.localizedDescription, privacy: .public)")
        }
    }

    private func loadUserPlaylists(uid: Int?) async {
        guard let uid else { return }
        do {
            let all = try await NetworkManager.shared.userPlaylists(uid: uid, limit: 50)
            // 区分自己创建的和收藏的，并过滤掉网易云自带的「喜欢的音乐」（已与上方资料库入口重复）
            userPlaylists = all.filter {
                $0.userId == uid && !$0.name.trimmingCharacters(in: .whitespacesAndNewlines).hasSuffix("喜欢的音乐")
            }
            subscribedPlaylists = all.filter { $0.userId != uid }
        } catch {
            AppLogger.ui.error("加载用户歌单失败: \(error.localizedDescription, privacy: .public)")
        }
    }
}

#Preview {
    Sidebar(selection: .constant("home"))
        .environment(PlayerManager())
        .environment(ThemeManager.shared)
        .environment(LanguageManager.shared)
}

private struct AudioSourceSettingsFooterButton: View {
    @State private var isHovered = false

    var body: some View {
        Button {
            NotificationCenter.default.post(name: .OrcaMusicOpenAudioSourceSettings, object: nil)
        } label: {
            Image(systemName: "antenna.radiowaves.left.and.right")
                .font(.system(size: 11))
                .foregroundStyle(.secondary)
                .frame(width: 28, height: 26)
                .background(
                    RoundedRectangle(cornerRadius: 6)
                        .fill(isHovered ? Color.primary.opacity(0.08) : Color.primary.opacity(0.04))
                )
                .overlay(
                    RoundedRectangle(cornerRadius: 6)
                        .stroke(Color.primary.opacity(isHovered ? 0.12 : 0.04), lineWidth: 0.5)
                )
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { isHovered = $0 }
        .help("音源与试听设置 (⌘,)".localized)
    }
}


/// Apple Music 式侧边栏模糊：withinWindow 混合，模糊同窗内穿到侧边栏底下的卡片
struct SidebarVisualEffect: NSViewRepresentable {
    func makeNSView(context: Context) -> NSVisualEffectView {
        let view = NSVisualEffectView()
        view.material = .sidebar
        view.blendingMode = .withinWindow
        view.state = .active
        return view
    }
    func updateNSView(_ nsView: NSVisualEffectView, context: Context) {}
}
