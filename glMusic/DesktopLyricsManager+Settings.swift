import SwiftUI
import AppKit

extension DesktopLyricsManager {
    func toggleSettings() {
        if isShowingSettings {
            closeSettings()
        } else {
            guard Date().timeIntervalSince(lastClosedTimestamp) >= 0.25 else { return }
            isShowingSettings = true
        }
    }

    func closeSettings() {
        lastClosedTimestamp = Date()
        isShowingSettings = false
    }

    func resetPositionAndSize() {
        guard let panel else { return }
        let screenFrame = Self.mainScreenVisibleFrame
        let defaultWidth: CGFloat = 720
        let defaultHeight: CGFloat = 96
        let newFrame = NSRect(
            x: screenFrame.midX - (defaultWidth / 2),
            y: screenFrame.minY + 40,
            width: defaultWidth,
            height: defaultHeight
        )
        panel.setFrame(newFrame, display: true, animate: true)
        self.windowWidth = defaultWidth
        self.windowHeight = defaultHeight
        self.fontSize = 22.0
        self.backgroundStyle = .frosted
        saveCurrentFrame()
        if let sPanel = settingsPanel { positionSettingsPanel(sPanel) }
    }

    func updateSettingsPanelVisibility() {
        if isShowingSettings {
            showSettingsPanel()
            startOutsideClickMonitor()
        } else {
            stopOutsideClickMonitor()
            settingsPanel?.orderOut(nil)
        }
    }

    func startOutsideClickMonitor() {
        stopOutsideClickMonitor()

        outsideClickGlobalMonitor = NSEvent.addGlobalMonitorForEvents(
            matching: [.leftMouseDown, .rightMouseDown]
        ) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self, self.isShowingSettings, let sPanel = self.settingsPanel else { return }
                if !sPanel.frame.contains(NSEvent.mouseLocation) { self.closeSettings() }
            }
        }

        outsideClickLocalMonitor = NSEvent.addLocalMonitorForEvents(
            matching: [.leftMouseDown, .rightMouseDown]
        ) { [weak self] event in
            guard let self, self.isShowingSettings, let sPanel = self.settingsPanel else { return event }
            if !sPanel.frame.contains(NSEvent.mouseLocation) { self.closeSettings() }
            return event
        }
    }

    func stopOutsideClickMonitor() {
        if let m = outsideClickGlobalMonitor { NSEvent.removeMonitor(m); outsideClickGlobalMonitor = nil }
        if let m = outsideClickLocalMonitor { NSEvent.removeMonitor(m); outsideClickLocalMonitor = nil }
    }

    func showSettingsPanel() {
        if let existing = settingsPanel {
            positionSettingsPanel(existing)
            existing.makeKeyAndOrderFront(nil)
            return
        }

        let contentView = DesktopLyricsSettingsWindowView(manager: self) { [weak self] in
            self?.closeSettings()
        }
        .environment(ThemeManager.shared)
        .environment(LanguageManager.shared)

        let panel = Self.makeFloatingPanel(
            rect: NSRect(x: 0, y: 0, width: 320, height: 285),
            styleMask: [.borderless, .nonactivatingPanel],
            level: .floating + 1,
            hasShadow: true,
            // 设置面板不能拖背景移动窗口，否则拖动条的拖动会被窗口拖动抢走；
            // 且必须能成为 key window，否则 Slider 拖不动
            movableByBackground: false,
            allowsKeyWindow: true,
            rootView: contentView
        )
        panel.hidesOnDeactivate = false

        self.settingsPanel = panel
        positionSettingsPanel(panel)
        panel.makeKeyAndOrderFront(nil)
    }

    func positionSettingsPanel(_ panel: NSPanel) {
        let width = panel.frame.width
        let height = panel.frame.height
        let sFrame = Self.mainScreenVisibleFrame

        var posX = sFrame.midX - (width / 2)
        var posY = sFrame.midY - (height / 2)

        if let lyricsPanel = self.panel {
            let lFrame = lyricsPanel.frame
            posX = max(sFrame.minX + 16, min(sFrame.maxX - width - 16, lFrame.midX - (width / 2)))
            posY = (lFrame.maxY + height + 16 < sFrame.maxY)
                ? lFrame.maxY + 10
                : max(sFrame.minY + 16, lFrame.minY - height - 10)
        }
        panel.setFrameOrigin(NSPoint(x: posX, y: posY))
    }

    func updatePanelLockState() {
        guard let panel else { return }
        // 锁定后两种背景都全穿透、控件全隐藏，解锁走应用内或 ⇧⌘L
        panel.ignoresMouseEvents = isLocked
        panel.isMovableByWindowBackground = !isLocked
        if isLocked { closeSettings() }
    }
}
