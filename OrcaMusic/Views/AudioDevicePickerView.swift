//
//  AudioDevicePickerView.swift
//  OrcaMusic
//
//  Created by go love on 11/7/26.
//

import SwiftUI

struct AudioDevicePickerView: View {
    @Environment(ThemeManager.self) private var themeManager
    private var deviceManager = AudioDeviceManager.shared
    var onSelect: (() -> Void)?

    init(onSelect: (() -> Void)? = nil) {
        self.onSelect = onSelect
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            PopoverPickerHeader(
                icon: "airplayaudio",
                title: "播放设备".localized,
                trailingText: deviceManager.currentDevice?.transportDescription,
                subtitle: "选择音频输出目标，声音将实时切换至所选设备".localized
            )

            VStack(spacing: 4) {
                ForEach(deviceManager.outputDevices) { device in
                    let isSelected = device.id == deviceManager.currentDeviceID
                    Button {
                        deviceManager.selectDevice(device)
                        onSelect?()
                    } label: {
                        HStack(spacing: 10) {
                            Image(systemName: device.iconName)
                                .font(.system(size: 15))
                                .foregroundStyle(isSelected ? themeManager.accentColor : .secondary)
                                .frame(width: 22)

                            VStack(alignment: .leading, spacing: 2) {
                                Text(device.name)
                                    .font(.system(size: 13, weight: isSelected ? .semibold : .medium))
                                    .foregroundStyle(isSelected ? themeManager.accentColor : .primary)
                                    .lineLimit(1)

                                Text(device.transportDescription)
                                    .font(.system(size: 10))
                                    .foregroundStyle(.secondary)
                            }

                            Spacer()

                            if isSelected {
                                Image(systemName: "checkmark")
                                    .font(.system(size: 12, weight: .bold))
                                    .foregroundStyle(themeManager.accentColor)
                            }
                        }
                        .padding(.horizontal, 10)
                        .padding(.vertical, 7)
                        .background(
                            RoundedRectangle(cornerRadius: 8)
                                .fill(isSelected ? themeManager.accentColor.opacity(0.12) : Color.primary.opacity(0.04))
                        )
                        .overlay(
                            RoundedRectangle(cornerRadius: 8)
                                .stroke(isSelected ? themeManager.accentColor.opacity(0.5) : Color.clear, lineWidth: 1)
                        )
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
            }

            Divider()

            Button {
                deviceManager.openSystemSoundSettings()
            } label: {
                HStack(spacing: 6) {
                    Image(systemName: "gearshape").font(.system(size: 11))
                    Text("声音偏好设置...".localized).font(.system(size: 11))
                    Spacer()
                    Image(systemName: "arrow.up.forward.app").font(.system(size: 10))
                }
                .foregroundStyle(.secondary)
                .padding(.horizontal, 6)
                .padding(.vertical, 3)
            }
            .buttonStyle(.plain)
        }
        .padding(14)
        .frame(width: 270)
        .onAppear {
            deviceManager.refreshDevices()
        }
    }
}

struct AudioDevicePickerButton: View {
    enum Style {
        case playerBar
        case lyrics
    }

    var style: Style = .playerBar
    @Environment(ThemeManager.self) private var themeManager
    private var deviceManager = AudioDeviceManager.shared
    @State private var showPopover = false
    @State private var isHovered = false

    init(style: Style = .playerBar) {
        self.style = style
    }

    private var foregroundColor: Color {
        if showPopover || deviceManager.currentDevice?.isBuiltIn == false {
            return themeManager.accentColor
        }
        switch style {
        case .playerBar: return isHovered ? .primary : .secondary
        case .lyrics: return isHovered ? .white : .white.opacity(0.7)
        }
    }

    var body: some View {
        let iconSize: CGFloat = style == .playerBar ? 18 : 20
        let frameSize: CGFloat = style == .playerBar ? 24 : 28

        Button {
            showPopover.toggle()
        } label: {
            Image(systemName: deviceManager.buttonIconName)
                .font(.system(size: iconSize))
                .foregroundStyle(foregroundColor)
                .frame(width: frameSize, height: frameSize)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { isHovered = $0 }
        .help("播放设备 (当前: %@)".localized(with: deviceManager.currentDevice?.name ?? "内置扬声器".localized))
        .popover(isPresented: $showPopover, arrowEdge: style == .playerBar ? .top : .bottom) {
            AudioDevicePickerView { showPopover = false }
        }
    }
}

#Preview {
    AudioDevicePickerView()
        .environment(ThemeManager.shared)
        .environment(LanguageManager.shared)
}
