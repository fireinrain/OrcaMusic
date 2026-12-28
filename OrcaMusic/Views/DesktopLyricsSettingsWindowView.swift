//
//  DesktopLyricsSettingsWindowView.swift
//  OrcaMusic
//

import SwiftUI
import AppKit

struct DesktopLyricsSettingsWindowView: View {
    var manager: DesktopLyricsManager
    var onClose: () -> Void
    @Environment(ThemeManager.self) private var themeManager

    var body: some View {
        VStack(spacing: 0) {
            // MARK: - 标题栏与关闭
            HStack {
                HStack(spacing: 6) {
                    Image(systemName: "paintpalette.fill")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(themeManager.accentColor)
                    Text("桌面歌词外观设置".localized)
                        .font(.system(size: 13, weight: .bold))
                        .foregroundStyle(.primary)
                }

                Spacer()

                Button {
                    onClose()
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .font(.system(size: 14))
                        .foregroundStyle(.secondary)
                }
                .buttonStyle(.plain)
                .keyboardShortcut(.cancelAction)
                .help("关闭外观设置 (ESC)".localized)
            }
            .padding(.horizontal, 16)
            .padding(.top, 12)
            .padding(.bottom, 8)

            Divider().opacity(0.3)

            // MARK: - 配置项列表
            VStack(alignment: .leading, spacing: 10) {
                // 1. 背景风格
                VStack(alignment: .leading, spacing: 4) {
                    Text("背景风格".localized)
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(.secondary)

                    Picker("", selection: Bindable(manager).backgroundStyle) {
                        ForEach(DesktopLyricsBackgroundStyle.allCases) { style in
                            Text(style.displayName).tag(style)
                        }
                    }
                    .pickerStyle(.segmented)
                }

                // 2. 窗口宽度微调
                VStack(alignment: .leading, spacing: 4) {
                    HStack {
                        Text("窗口宽度".localized)
                            .font(.system(size: 11, weight: .medium))
                            .foregroundStyle(.secondary)
                        Spacer()
                        Text("\(Int(manager.windowWidth)) pt")
                            .font(.system(size: 11).monospacedDigit())
                            .foregroundStyle(.secondary)
                    }

                    DesktopLyricsSlider(
                        value: Binding(
                            get: { Double(manager.windowWidth) },
                            set: { manager.setWidth(CGFloat($0)) }
                        ),
                        range: 480...1300,
                        step: 10,
                        accent: themeManager.accentColor
                    )
                }

                // 4. 字号调节
                HStack {
                    Text("歌词字号".localized)
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(.secondary)
                    Spacer()
                    HStack(spacing: 8) {
                        Button {
                            manager.decreaseFontSize()
                        } label: {
                            Image(systemName: "minus")
                                .font(.system(size: 10, weight: .bold))
                                .frame(width: 22, height: 20)
                                .background(Color.primary.opacity(0.08), in: RoundedRectangle(cornerRadius: 4))
                        }
                        .buttonStyle(.plain)

                        Text("\(Int(manager.fontSize)) pt")
                            .font(.system(size: 11).monospacedDigit())
                            .frame(minWidth: 40)

                        Button {
                            manager.increaseFontSize()
                        } label: {
                            Image(systemName: "plus")
                                .font(.system(size: 10, weight: .bold))
                                .frame(width: 22, height: 20)
                                .background(Color.primary.opacity(0.08), in: RoundedRectangle(cornerRadius: 4))
                        }
                        .buttonStyle(.plain)
                    }
                }

                // 5. 歌词译文开关
                Toggle("显示歌词翻译 (如有)".localized, isOn: Bindable(manager).showTranslation)
                    .font(.system(size: 11))
                    .toggleStyle(.switch)
                    .controlSize(.small)

                Divider().opacity(0.3)
                    .padding(.vertical, 1)

                // 6. 恢复默认位置与尺寸
                HStack {
                    Spacer()
                    Button {
                        manager.resetPositionAndSize()
                    } label: {
                        HStack(spacing: 4) {
                            Image(systemName: "arrow.counterclockwise")
                                .font(.system(size: 10))
                            Text("恢复默认位置与尺寸".localized)
                                .font(.system(size: 11))
                        }
                        .foregroundStyle(.secondary)
                    }
                    .buttonStyle(.plain)
                    Spacer()
                }
            }
            .padding(.horizontal, 16)
            .padding(.top, 10)
            .padding(.bottom, 12)
        }
        .frame(width: 320, height: 285)
        .background(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .fill(.ultraThinMaterial)
                .overlay(
                    RoundedRectangle(cornerRadius: 14, style: .continuous)
                        .stroke(Color.primary.opacity(0.12), lineWidth: 1)
                )
        )
        .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
    }
}

// MARK: - 原生拖动条（SwiftUI Slider/手势在悬浮设置面板里圆点不跟随，改用 NSSlider）

private struct DesktopLyricsSlider: NSViewRepresentable {
    @Binding var value: Double
    let range: ClosedRange<Double>
    var step: Double = 0
    let accent: Color
    var isEnabled: Bool = true

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    func makeNSView(context: Context) -> NSSlider {
        let slider = NSSlider(value: value, minValue: range.lowerBound, maxValue: range.upperBound, target: context.coordinator, action: #selector(Coordinator.changed(_:)))
        slider.isContinuous = true
        slider.controlSize = .small
        return slider
    }

    func updateNSView(_ slider: NSSlider, context: Context) {
        context.coordinator.parent = self
        slider.minValue = range.lowerBound
        slider.maxValue = range.upperBound
        if abs(slider.doubleValue - value) > 0.0001 {
            slider.doubleValue = value
        }
        slider.isEnabled = isEnabled
        slider.trackFillColor = NSColor(accent)
    }

    final class Coordinator: NSObject {
        var parent: DesktopLyricsSlider
        init(_ parent: DesktopLyricsSlider) { self.parent = parent }

        @MainActor @objc func changed(_ sender: NSSlider) {
            var newValue = sender.doubleValue
            if parent.step > 0 {
                newValue = (newValue / parent.step).rounded() * parent.step
                sender.doubleValue = newValue
            }
            parent.value = min(parent.range.upperBound, max(parent.range.lowerBound, newValue))
        }
    }
}
