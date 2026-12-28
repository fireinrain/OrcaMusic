import AppKit

/// Apple Music 式菜单快捷键（空格播放/暂停、⌘方向键切歌/音量）在文本编辑时
/// 必须让给输入框：菜单 key equivalent 默认会抢在文本框之前触发，
/// 导致搜索框里打空格变成暂停、⌘← 变成上一首而不是光标到行首。
/// 这里在本地事件分发最前面拦截：正在编辑文本时，把按键直接交给文本框并吞掉，
/// 菜单快捷键不再触发；不在编辑时不干预，菜单快捷键照常工作并显示在菜单里。
@MainActor
final class KeyboardShortcutGuard {
    static let shared = KeyboardShortcutGuard()
    private var monitor: Any?

    func install() {
        guard monitor == nil else { return }
        monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { event in
            guard Self.isPlaybackShortcut(event),
                  let responder = NSApp.keyWindow?.firstResponder,
                  responder is NSTextView || responder is NSTextField else {
                return event
            }
            responder.keyDown(with: event)
            return nil
        }
    }

    private static func isPlaybackShortcut(_ event: NSEvent) -> Bool {
        let flags = event.modifierFlags.intersection([.command, .option, .shift, .control])
        // 空格（无修饰键）= 播放/暂停
        if event.keyCode == 49 { return flags.isEmpty }
        // ⌘←/→/↑/↓ = 上一首/下一首/音量
        if flags == [.command] {
            return [123, 124, 125, 126].contains(event.keyCode)
        }
        return false
    }
}
