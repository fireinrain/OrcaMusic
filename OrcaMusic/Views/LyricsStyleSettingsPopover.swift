import SwiftUI

/// 歌词显示样式配置弹窗
struct LyricsStyleSettingsPopover: View {
    @Environment(ThemeManager.self) private var themeManager
    @Environment(PlayerManager.self) private var player
    private var styleManager = LyricsStyleManager.shared

    private var isWordSynced: Bool {
        player.lyrics.contains(where: { $0.isWordSynced })
    }

    var body: some View {
        @Bindable var mgr = styleManager

        VStack(alignment: .leading, spacing: 14) {
            // 头部
            HStack(spacing: 8) {
                Image(systemName: "textformat.size")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(themeManager.accentColor)

                Text("歌词显示样式".localized)
                    .font(.headline)

                Spacer()
            }

            Divider()

            // 1. 对齐方式
            VStack(alignment: .leading, spacing: 6) {
                Text("文本对齐".localized)
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(.secondary)

                Picker("文本对齐".localized, selection: $mgr.alignment) {
                    ForEach(LyricsAlignment.allCases) { item in
                        Label(item.title, systemImage: item.iconName)
                            .tag(item)
                    }
                }
                .pickerStyle(.segmented)
            }

            // 2. 字号规格
            VStack(alignment: .leading, spacing: 6) {
                Text("字号大小".localized)
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(.secondary)

                Picker("字号大小".localized, selection: $mgr.fontSize) {
                    ForEach(LyricsFontSize.allCases) { item in
                        Text(item.title).tag(item)
                    }
                }
                .pickerStyle(.segmented)
            }

            // 3. 动效模式
            VStack(alignment: .leading, spacing: 6) {
                Text("动效模式".localized)
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(.secondary)

                Picker("动效模式".localized, selection: $mgr.animationMode) {
                    ForEach(LyricsAnimationMode.allCases) { item in
                        Label(item.title, systemImage: item.iconName)
                            .tag(item)
                    }
                }
                .pickerStyle(.segmented)

                if mgr.animationMode == .karaoke {
                    HStack(spacing: 5) {
                        Image(systemName: isWordSynced ? "checkmark.circle.fill" : "info.circle")
                            .font(.system(size: 10))
                            .foregroundStyle(isWordSynced ? themeManager.accentColor : .secondary)

                        Text(isWordSynced ? "已匹配官方毫秒级逐字时间轴".localized : "当前歌曲使用标准歌词进行平滑渲染".localized)
                            .font(.system(size: 10))
                            .foregroundStyle(.secondary)
                    }
                    .padding(.top, 2)
                }
            }

            Divider()

            // 4. 时间轴微调 (Offset)
            VStack(alignment: .leading, spacing: 6) {
                HStack {
                    Text("时间轴微调".localized)
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(.secondary)

                    Spacer()

                    if mgr.lyricOffsetMs != 0 {
                        Button("重置".localized) {
                            mgr.lyricOffsetMs = 0
                        }
                        .font(.system(size: 11))
                        .foregroundStyle(themeManager.accentColor)
                        .buttonStyle(.plain)
                    }
                }

                HStack(spacing: 8) {
                    Button {
                        mgr.lyricOffsetMs = max(-2000, mgr.lyricOffsetMs - 50)
                    } label: {
                        Image(systemName: "minus")
                            .font(.system(size: 11, weight: .bold))
                            .frame(width: 26, height: 24)
                            .background(Color.primary.opacity(0.06), in: RoundedRectangle(cornerRadius: 6))
                    }
                    .buttonStyle(.plain)
                    .help("提前 50ms (快于人声)".localized)

                    Spacer()

                    Text(offsetDisplayText(mgr.lyricOffsetMs))
                        .font(.system(size: 11, weight: .semibold).monospacedDigit())
                        .foregroundStyle(mgr.lyricOffsetMs == 0 ? .secondary : themeManager.accentColor)

                    Spacer()

                    Button {
                        mgr.lyricOffsetMs = min(2000, mgr.lyricOffsetMs + 50)
                    } label: {
                        Image(systemName: "plus")
                            .font(.system(size: 11, weight: .bold))
                            .frame(width: 26, height: 24)
                            .background(Color.primary.opacity(0.06), in: RoundedRectangle(cornerRadius: 6))
                    }
                    .buttonStyle(.plain)
                    .help("延后 50ms (慢于人声)".localized)
                }
                .padding(.horizontal, 8)
                .padding(.vertical, 5)
                .background(Color.primary.opacity(0.04), in: RoundedRectangle(cornerRadius: 8))

                Text("若歌词慢于人声点「-」提前，快于人声点「+」延后".localized)
                    .font(.system(size: 10))
                    .foregroundStyle(.secondary)
            }

            Divider()

            // 5. 细节动效与开关
            VStack(alignment:.leading,spacing: 10) {
                Toggle(isOn: $mgr.isDepthBlurEnabled) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("景深虚焦效果".localized)
                            .font(.system(size: 13, weight: .medium))
                        Text("非当前行随距离自然失焦虚化".localized)
                            .font(.system(size: 10))
                            .foregroundStyle(.secondary)
                    }
                }
                .toggleStyle(.switch)

                Toggle(isOn: $mgr.isTranslationEnabled) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("显示外语翻译".localized)
                            .font(.system(size: 13, weight: .medium))
                        Text("双语对照显示".localized)
                            .font(.system(size: 10))
                            .foregroundStyle(.secondary)
                    }
                }
                .toggleStyle(.switch)

                Toggle(isOn: $mgr.isFluidMotionEnabled) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("动态流光背景".localized)
                            .font(.system(size: 13, weight: .medium))
                        Text("Apple Music 风格微光流体呼吸漫游".localized)
                            .font(.system(size: 10))
                            .foregroundStyle(.secondary)
                    }
                }
                .toggleStyle(.switch)
            }
        }
        .padding(16)
        .frame(width: 270)
    }

    private func offsetDisplayText(_ offsetMs: Double) -> String {
        if abs(offsetMs) < 1 {
            return "精准同步 (0ms)".localized
        } else if offsetMs > 0 {
            return String(format: "延后 +%dms".localized, Int(offsetMs))
        } else {
            return String(format: "提前 %dms".localized, Int(offsetMs))
        }
    }
}

