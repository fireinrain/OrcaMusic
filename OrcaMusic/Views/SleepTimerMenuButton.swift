import SwiftUI

struct SleepTimerMenuButton: View {
    @Environment(PlayerManager.self) private var player
    @State private var sleepTimer = SleepTimerManager.shared

    var body: some View {
        Menu {
            Section("睡眠定时器".localized) {
                if sleepTimer.isActive {
                    Button(role: .destructive) {
                        sleepTimer.cancel()
                    } label: {
                        let text = String(format: "%@ (%@)", "关闭定时器".localized, sleepTimer.remainingFormatted)
                        Label(text, systemImage: "xmark.circle")
                    }

                    Divider()
                }

                ForEach(SleepTimerOption.minutePresets, id: \.self) { minutes in
                    let option = SleepTimerOption.minutes(minutes)
                    Button {
                        sleepTimer.start(option: option, player: player)
                    } label: {
                        optionLabel(option: option, title: option.title)
                    }
                }

                Divider()

                Button {
                    sleepTimer.start(option: .endOfSong, player: player)
                } label: {
                    optionLabel(option: .endOfSong, title: "播完当前歌曲停止".localized)
                }
            }
        } label: {
            HStack(spacing: 3) {
                Image(systemName: sleepTimer.isActive ? "moon.zzz.fill" : "moon")
                    .font(.system(size: 14))
                if sleepTimer.isActive {
                    Text(sleepTimer.shortBadgeText)
                        .font(.system(size: 10, weight: .bold).monospacedDigit())
                }
            }
            .foregroundStyle(sleepTimer.isActive ? ThemeManager.shared.accentColor : .secondary)
            .contentShape(Rectangle())
        }
        .menuStyle(.borderlessButton)
        .menuIndicator(.hidden)
        .fixedSize()
        .help(
            sleepTimer.isActive
                ? String(format: "%@: %@", "睡眠定时器运行中".localized, sleepTimer.remainingFormatted)
                : "睡眠定时器".localized
        )
    }

    @ViewBuilder
    private func optionLabel(option: SleepTimerOption, title: String) -> some View {
        HStack {
            Text(title)
            if sleepTimer.activeOption == option {
                Image(systemName: "checkmark")
            }
        }
    }
}
