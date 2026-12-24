//
//  AudioSourceSettingsView.swift
//  glMusic
//
//  Created by go love on 12/14/26.
//

import SwiftUI
import AppKit
import UniformTypeIdentifiers
import NeteaseCloudMusicAPI

/// 原生毛玻璃背景（SwiftUI Material 在 sheet 上不透出，用 NSVisualEffectView）
private struct SheetVisualEffectBackground: NSViewRepresentable {
    func makeNSView(context: Context) -> NSVisualEffectView {
        let view = NSVisualEffectView()
        view.material = .hudWindow
        view.blendingMode = .behindWindow
        view.state = .active
        return view
    }

    func updateNSView(_ nsView: NSVisualEffectView, context: Context) {}
}

struct AudioSourceSettingsView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(ThemeManager.self) private var themeManager
    @State private var sourceManager = AudioSourceManager.shared

    @State private var showAddCustomSheet = false
    @State private var customSourceType: CustomSourceKindOption = .customHTTP
    @State private var customName = ""
    @State private var customURL = ""
    @State private var customTemplate = ""

    @State private var errorMessage: String?
    @State private var statusMessage: String?
    @State private var cacheSizeText: String = "..."
    @State private var isClearingCache = false

    private enum CustomSourceKindOption: String, CaseIterable, Identifiable {
        case customHTTP = "自定义 HTTP API"
        case serverMatch = "后端解灰 (match)"
        case serverNcmget = "后端解灰 (ncmget)"

        var id: String { rawValue }

        var placeholderURL: String {
            switch self {
            case .customHTTP: return "https://example.com/api.php"
            case .serverMatch, .serverNcmget: return "http://127.0.0.1:3000"
            }
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            headerSection

            Divider()

            autoUnblockToggleCard

            sourcesListSection

            cacheSection

            if let errorMessage {
                feedbackBanner(text: errorMessage, isError: true)
            } else if let statusMessage {
                feedbackBanner(text: statusMessage, isError: false)
            }

            footerButtons
        }
        .padding(20)
        .frame(width: 560, height: 540)
        .background { SheetVisualEffectBackground().ignoresSafeArea() }
        
        .task {
            await refreshCacheSize()
        }
        .sheet(isPresented: $showAddCustomSheet) {
            addCustomSourceSheet
        }
    }

    // MARK: - Header

    private var headerSection: some View {
        HStack(spacing: 12) {
            ZStack {
                RoundedRectangle(cornerRadius: 10)
                    .fill(themeManager.accentColor.opacity(0.14))
                    .frame(width: 38, height: 38)
                Image(systemName: "antenna.radiowaves.left.and.right")
                    .font(.system(size: 17, weight: .semibold))
                    .foregroundStyle(themeManager.accentColor)
            }

            VStack(alignment: .leading, spacing: 3) {
                Text("音源与试听设置".localized)
                    .font(.system(size: 16, weight: .bold))
                Text("当歌曲受限仅返回 30s 试听时，按顺序尝试已启用音源，且不会缓存试听片段".localized)
                    .font(.system(size: 11.5))
                    .foregroundStyle(.secondary)
            }

            Spacer()
        }
    }

    // MARK: - Toggle Card

    private var autoUnblockToggleCard: some View {
        HStack {
            VStack(alignment: .leading, spacing: 2) {
                Text("自动换源匹配".localized)
                    .font(.system(size: 13, weight: .semibold))
                Text("检测到 VIP 试听或空链接时自动按歌名、歌手与 ID 匹配可用音源".localized)
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
            }
            Spacer()
            Toggle("", isOn: $sourceManager.autoUnblockEnabled)
                .toggleStyle(.switch)
                .labelsHidden()
                .tint(themeManager.accentColor)
        }
        .padding(12)
        .background(.quaternary.opacity(0.45), in: RoundedRectangle(cornerRadius: 10))
    }

    // MARK: - Sources List

    private var sourcesListSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text("音源优先级队列".localized)
                    .font(.system(size: 12.5, weight: .semibold))
                    .foregroundStyle(.secondary)
                Spacer()
                Button {
                    importJSScriptFile()
                } label: {
                    Label("导入 JS 脚本".localized, systemImage: "doc.badge.plus")
                        .font(.system(size: 11.5, weight: .medium))
                }
                .buttonStyle(.bordered)
                .controlSize(.small)

                Button {
                    customName = ""
                    customURL = ""
                    customTemplate = ""
                    customSourceType = .customHTTP
                    errorMessage = nil
                    showAddCustomSheet = true
                } label: {
                    Label("添加服务地址".localized, systemImage: "link.badge.plus")
                        .font(.system(size: 11.5, weight: .medium))
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
            }

            ScrollView {
                VStack(spacing: 6) {
                    ForEach(Array(sourceManager.sources.enumerated()), id: \.element.id) { index, source in
                        sourceRow(source, index: index, total: sourceManager.sources.count)
                    }
                }
                .padding(2)
            }
            .frame(maxHeight: .infinity)
            .padding(8)
            .background(.quaternary.opacity(0.32), in: RoundedRectangle(cornerRadius: 10))
        }
    }

    private func sourceRow(_ source: UnblockSourceConfig, index: Int, total: Int) -> some View {
        HStack(spacing: 10) {
            Text("#\(index + 1)")
                .font(.system(size: 11, weight: .semibold, design: .monospaced))
                .foregroundStyle(.secondary)
                .frame(width: 24, alignment: .leading)

            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 6) {
                    Text(source.displayName)
                        .font(.system(size: 12.5, weight: .semibold))
                        .foregroundStyle(source.isEnabled ? .primary : .secondary)
                        .lineLimit(1)

                    Text(source.typeBadge)
                        .font(.system(size: 9.5, weight: .bold))
                        .padding(.horizontal, 5)
                        .padding(.vertical, 1.5)
                        .background(themeManager.accentColor.opacity(0.14), in: Capsule())
                        .foregroundStyle(themeManager.accentColor)
                }

                Text(source.detailDescription)
                    .font(.system(size: 10.5))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }

            Spacer()

            HStack(spacing: 2) {
                Button {
                    sourceManager.moveSources(fromOffsets: IndexSet(integer: index), toOffset: index - 1)
                } label: {
                    Image(systemName: "chevron.up")
                        .font(.system(size: 10, weight: .semibold))
                        .frame(width: 20, height: 20)
                }
                .buttonStyle(.plain)
                .disabled(index == 0)
                .opacity(index == 0 ? 0.3 : 0.8)
                .help("上移优先级".localized)

                Button {
                    sourceManager.moveSources(fromOffsets: IndexSet(integer: index), toOffset: index + 2)
                } label: {
                    Image(systemName: "chevron.down")
                        .font(.system(size: 10, weight: .semibold))
                        .frame(width: 20, height: 20)
                }
                .buttonStyle(.plain)
                .disabled(index >= total - 1)
                .opacity(index >= total - 1 ? 0.3 : 0.8)
                .help("下移优先级".localized)
            }

            Toggle("", isOn: Binding(
                get: { source.isEnabled },
                set: { _ in sourceManager.toggleSource(id: source.id) }
            ))
            .toggleStyle(.switch)
            .controlSize(.small)
            .labelsHidden()
            .tint(themeManager.accentColor)

            if !source.isBuiltIn {
                Button(role: .destructive) {
                    sourceManager.removeSource(id: source.id)
                } label: {
                    Image(systemName: "trash")
                        .font(.system(size: 11))
                        .foregroundStyle(.red.opacity(0.8))
                        .frame(width: 22, height: 22)
                }
                .buttonStyle(.plain)
                .help("移除此音源".localized)
            }
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 8)
        .background(.background.opacity(0.75), in: RoundedRectangle(cornerRadius: 8))
    }

    // MARK: - Cache Section

    private var cacheSection: some View {
        HStack {
            VStack(alignment: .leading, spacing: 2) {
                Text("在线流媒体缓存：%@".localized(with: cacheSizeText))
                    .font(.system(size: 12.5, weight: .medium))
                Text("若之前播放曾缓存过 30s 试听片段，登录 VIP 或更换音源后建议清理一次".localized)
                    .font(.system(size: 10.5))
                    .foregroundStyle(.secondary)
            }
            Spacer()
            Button {
                Task { await clearStreamingCache() }
            } label: {
                if isClearingCache {
                    ProgressView().controlSize(.small)
                } else {
                    Text("清空音频缓存".localized)
                        .font(.system(size: 11.5, weight: .medium))
                }
            }
            .buttonStyle(.bordered)
            .controlSize(.small)
            .disabled(isClearingCache)
        }
        .padding(12)
        .background(.quaternary.opacity(0.45), in: RoundedRectangle(cornerRadius: 10))
    }

    // MARK: - Footer

    private var footerButtons: some View {
        HStack {
            Button("恢复默认".localized) {
                sourceManager.resetToDefault()
                errorMessage = nil
                statusMessage = "已恢复默认音源配置".localized
            }
            .buttonStyle(.bordered)

            Spacer()

            Button("完成".localized) {
                dismiss()
            }
            .keyboardShortcut(.defaultAction)
            .buttonStyle(.borderedProminent)
            .tint(themeManager.accentColor)
        }
    }

    private func feedbackBanner(text: String, isError: Bool) -> some View {
        HStack(spacing: 6) {
            Image(systemName: isError ? "exclamationmark.triangle.fill" : "checkmark.circle.fill")
                .font(.system(size: 11.5))
                .foregroundStyle(isError ? .orange : .green)
            Text(text)
                .font(.system(size: 11.5))
                .foregroundStyle(.primary)
                .lineLimit(2)
            Spacer()
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 7)
        .background(
            (isError ? Color.orange : Color.green).opacity(0.12),
            in: RoundedRectangle(cornerRadius: 8)
        )
    }

    // MARK: - Add Custom Source Sub-sheet

    private var addCustomSourceSheet: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("添加自定义音源".localized)
                .font(.system(size: 15, weight: .bold))

            Picker("接口类型".localized, selection: $customSourceType) {
                ForEach(CustomSourceKindOption.allCases) { option in
                    Text(option.rawValue.localized).tag(option)
                }
            }
            .pickerStyle(.segmented)

            VStack(alignment: .leading, spacing: 4) {
                Text("显示名称".localized)
                    .font(.system(size: 11.5, weight: .medium))
                    .foregroundStyle(.secondary)
                TextField("例如：自建音源".localized, text: $customName)
                    .textFieldStyle(.roundedBorder)
            }

            VStack(alignment: .leading, spacing: 4) {
                Text("服务地址 (HTTP / HTTPS)".localized)
                    .font(.system(size: 11.5, weight: .medium))
                    .foregroundStyle(.secondary)
                TextField(customSourceType.placeholderURL, text: $customURL)
                    .textFieldStyle(.roundedBorder)
            }

            if customSourceType == .customHTTP {
                VStack(alignment: .leading, spacing: 4) {
                    Text("URL 模板（可选，支持 {baseURL} {id} {quality} {br}）".localized)
                        .font(.system(size: 11.5, weight: .medium))
                        .foregroundStyle(.secondary)
                    TextField("{baseURL}?types=url&id={id}&br={quality}", text: $customTemplate)
                        .textFieldStyle(.roundedBorder)
                }
            }

            if let errorMessage {
                Text(errorMessage)
                    .font(.system(size: 11.5))
                    .foregroundStyle(.red)
            }

            HStack {
                Spacer()
                Button("取消".localized) {
                    errorMessage = nil
                    showAddCustomSheet = false
                }
                Button("添加".localized) {
                    submitCustomSource()
                }
                .keyboardShortcut(.defaultAction)
                .buttonStyle(.borderedProminent)
                .tint(themeManager.accentColor)
                .disabled(customURL.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
        }
        .padding(20)
        .frame(width: 520)
        .background { SheetVisualEffectBackground().ignoresSafeArea() }
    }

    // MARK: - Actions

    private func importJSScriptFile() {
        let panel = NSOpenPanel()
        panel.title = "选择 JS 音源脚本".localized
        panel.message = "支持洛雪插件格式 (globalThis.lx) 或简单 getUrl(id, quality) 脚本".localized
        panel.prompt = "导入".localized
        panel.allowsMultipleSelection = false
        panel.canChooseFiles = true
        panel.canChooseDirectories = false
        if let jsType = UTType(filenameExtension: "js") {
            panel.allowedContentTypes = [jsType]
        }

        panel.begin { response in
            guard response == .OK, let url = panel.url else { return }
            Task { @MainActor in
                do {
                    let added = try await sourceManager.addJSScript(from: url)
                    errorMessage = nil
                    statusMessage = "已导入音源「%@」，并置于最高优先级".localized(with: added.displayName)
                } catch {
                    statusMessage = nil
                    errorMessage = error.localizedDescription
                }
            }
        }
    }

    private func submitCustomSource() {
        do {
            let added: UnblockSourceConfig
            switch customSourceType {
            case .customHTTP:
                added = try sourceManager.addCustomHTTP(
                    name: customName,
                    baseURL: customURL,
                    urlTemplate: customTemplate
                )
            case .serverMatch:
                added = try sourceManager.addServerBackend(
                    name: customName,
                    serverUrl: customURL,
                    mode: .match
                )
            case .serverNcmget:
                added = try sourceManager.addServerBackend(
                    name: customName,
                    serverUrl: customURL,
                    mode: .ncmget
                )
            }
            errorMessage = nil
            statusMessage = "已添加音源「%@」".localized(with: added.displayName)
            showAddCustomSheet = false
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    private func refreshCacheSize() async {
        cacheSizeText = await StreamingCacheManager.shared.currentCacheSizeFormatted()
    }

    private func clearStreamingCache() async {
        isClearingCache = true
        await StreamingCacheManager.shared.clearAll()
        await refreshCacheSize()
        isClearingCache = false
        statusMessage = "已清空在线音频缓存".localized
    }
}

#Preview {
    AudioSourceSettingsView()
        .environment(ThemeManager.shared)
}
