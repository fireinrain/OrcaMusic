//
//  ThemePickerView.swift
//  OrcaMusic
//
//  Created by go love on 11/3/26.
//

import SwiftUI

struct ThemePickerView: View {
    @Environment(ThemeManager.self) private var themeManager
    var onSelect: (() -> Void)?

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            PopoverPickerHeader(
                icon: "paintpalette.fill",
                title: "个性化主题".localized,
                trailingText: themeManager.currentTheme.localizedName,
                subtitle: "为应用选择一套你喜欢的清新色调，实时同步至全站操作、指示器与动效".localized
            )

            LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 12) {
                ForEach(AppTheme.allCases) { theme in
                    let isSelected = themeManager.currentTheme == theme
                    Button {
                        themeManager.select(theme)
                        onSelect?()
                    } label: {
                        HStack(spacing: 10) {
                            ZStack {
                                Circle()
                                    .fill(
                                        LinearGradient(
                                            colors: theme.gradientColors,
                                            startPoint: .topLeading,
                                            endPoint: .bottomTrailing
                                        )
                                    )
                                    .frame(width: 26, height: 26)

                                if isSelected {
                                    Image(systemName: "checkmark")
                                        .font(.system(size: 11, weight: .bold))
                                        .foregroundStyle(.white)
                                }
                            }
                            .shadow(color: theme.primaryColor.opacity(0.3), radius: 4, y: 2)

                            VStack(alignment: .leading, spacing: 2) {
                                Text(theme.localizedName)
                                    .font(.system(size: 13, weight: isSelected ? .semibold : .medium))
                                    .foregroundStyle(isSelected ? theme.primaryColor : .primary)
                                Text(theme.englishName)
                                    .font(.system(size: 10))
                                    .foregroundStyle(.secondary)
                            }

                            Spacer()
                        }
                        .padding(.horizontal, 10)
                        .padding(.vertical, 8)
                        .background(
                            RoundedRectangle(cornerRadius: 10)
                                .fill(isSelected ? theme.primaryColor.opacity(0.12) : Color.primary.opacity(0.04))
                        )
                        .overlay(
                            RoundedRectangle(cornerRadius: 10)
                                .stroke(isSelected ? theme.primaryColor : Color.clear, lineWidth: 1.5)
                        )
                    }
                    .buttonStyle(.plain)
                }
            }
        }
        .padding(16)
        .frame(width: 320)
    }
}

struct ThemePickerButton: View {
    @Environment(ThemeManager.self) private var themeManager
    @State private var showPopover = false

    var body: some View {
        SidebarFooterPillButton(
            helpText: "切换清新主题（当前: %@）".localized(with: themeManager.currentTheme.localizedName),
            isPresented: $showPopover,
            popoverWidth: 320
        ) {
            HStack(spacing: 5) {
                Circle()
                    .fill(
                        LinearGradient(
                            colors: themeManager.gradient,
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        )
                    )
                    .frame(width: 9, height: 9)
                Text(themeManager.currentTheme.localizedName)
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(.primary)
                    .lineLimit(1)
            }
        } popoverContent: {
            ThemePickerView { showPopover = false }
        }
    }
}

#Preview {
    ThemePickerView()
        .environment(ThemeManager.shared)
        .environment(LanguageManager.shared)
}
