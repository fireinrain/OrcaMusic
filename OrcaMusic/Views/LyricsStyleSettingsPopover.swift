import SwiftUI

/// 歌词显示样式配置弹窗
struct LyricsStyleSettingsPopover: View {
    @Environment(ThemeManager.self) private var themeManager
    private var styleManager = LyricsStyleManager.shared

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

            Divider()

            // 3. 细节动效与开关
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

            }
        }
        .padding(16)
        .frame(width: 270)
    }

}

