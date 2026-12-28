//
//  DesktopLyricsManager.swift
//  OrcaMusic
//
//  Created by go love on 11/10/26.
//

import AppKit
import SwiftUI

enum DesktopLyricsBackgroundStyle: String, CaseIterable, Identifiable, Codable {
    case frosted = "frosted"
    case transparent = "transparent"

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .frosted:     return "磨砂".localized
        case .transparent: return "全透".localized
        }
    }
}

final class DesktopLyricsPanel: NSPanel {
    // 设置面板需要能成为 key window，否则里面的 Slider 拖不动
    var allowsKeyWindow = false
    override var canBecomeKey: Bool { allowsKeyWindow }
    override var canBecomeMain: Bool { false }
    override func updateConstraintsIfNeeded() {}

    override func mouseDown(with event: NSEvent) {
        if isMovableByWindowBackground && !ignoresMouseEvents {
            performDrag(with: event)
        } else {
            super.mouseDown(with: event)
        }
    }
}

final class DesktopLyricsHostingView<Content: View>: NSHostingView<Content> {
    private var isUpdating = false

    override var intrinsicContentSize: NSSize {
        NSSize(width: NSView.noIntrinsicMetric, height: NSView.noIntrinsicMetric)
    }
    override func invalidateIntrinsicContentSize() {}
    override func updateConstraints() {}

    override func layout() {
        guard !isUpdating else { return }
        isUpdating = true
        super.layout()
        isUpdating = false
    }

    override func mouseDown(with event: NSEvent) {
        if let panel = window as? DesktopLyricsPanel,
           panel.isMovableByWindowBackground && !panel.ignoresMouseEvents {
            let hitView = hitTest(convert(event.locationInWindow, from: nil))
            if hitView === self || hitView == nil {
                panel.performDrag(with: event)
                return
            }
        }
        super.mouseDown(with: event)
    }
}

@MainActor
@Observable
final class DesktopLyricsManager {
    static let shared = DesktopLyricsManager()

    var isShowing: Bool = false {
        didSet {
            guard isInitialized else { return }
            UserDefaults.standard.set(isShowing, forKey: "desktop_lyrics_enabled")
            updatePanelVisibility()
            PlayerManager.shared?.updateTimeObserverFrequencyIfNeeded()
        }
    }

    var isLocked: Bool = false {
        didSet {
            guard isInitialized else { return }
            UserDefaults.standard.set(isLocked, forKey: "desktop_lyrics_locked")
            updatePanelLockState()
        }
    }

    var fontSize: CGFloat = 22.0 {
        didSet {
            guard isInitialized else { return }
            UserDefaults.standard.set(fontSize, forKey: "desktop_lyrics_font_size")
        }
    }

    var showTranslation: Bool = true {
        didSet {
            guard isInitialized else { return }
            UserDefaults.standard.set(showTranslation, forKey: "desktop_lyrics_show_translation")
        }
    }

    var backgroundStyle: DesktopLyricsBackgroundStyle = .frosted {
        didSet {
            guard isInitialized else { return }
            UserDefaults.standard.set(backgroundStyle.rawValue, forKey: "desktop_lyrics_bg_style")
            updatePanelLockState()
        }
    }

    var windowWidth: CGFloat = 720 {
        didSet {
            guard isInitialized else { return }
            UserDefaults.standard.set(Double(windowWidth), forKey: "desktop_lyrics_width")
        }
    }

    var windowHeight: CGFloat = 96 {
        didSet {
            guard isInitialized else { return }
            UserDefaults.standard.set(Double(windowHeight), forKey: "desktop_lyrics_height")
        }
    }

    var isShowingSettings: Bool = false {
        didSet { updateSettingsPanelVisibility() }
    }

    @ObservationIgnored var panel: NSPanel?
    @ObservationIgnored var settingsPanel: NSPanel?
    @ObservationIgnored var outsideClickGlobalMonitor: Any?
    @ObservationIgnored var outsideClickLocalMonitor: Any?
    @ObservationIgnored var lastClosedTimestamp: Date = .distantPast
    @ObservationIgnored private var isInitialized = false
    @ObservationIgnored private var saveFrameDebounceTimer: Timer?
    @ObservationIgnored private nonisolated(unsafe) var moveObserverToken: NSObjectProtocol?

    private init() {
        let defaults = UserDefaults.standard
        self.isShowing = defaults.bool(forKey: "desktop_lyrics_enabled")
        self.isLocked = defaults.bool(forKey: "desktop_lyrics_locked")

        let savedSize = defaults.double(forKey: "desktop_lyrics_font_size")
        if savedSize >= 14 && savedSize <= 40 { self.fontSize = CGFloat(savedSize) }

        if defaults.object(forKey: "desktop_lyrics_show_translation") != nil {
            self.showTranslation = defaults.bool(forKey: "desktop_lyrics_show_translation")
        }

        if let savedBg = defaults.string(forKey: "desktop_lyrics_bg_style"),
           let style = DesktopLyricsBackgroundStyle(rawValue: savedBg) {
            self.backgroundStyle = style
        }

        let savedW = defaults.double(forKey: "desktop_lyrics_width")
        if savedW >= 450 && savedW <= 1400 { self.windowWidth = CGFloat(savedW) }

        let savedH = defaults.double(forKey: "desktop_lyrics_height")
        if savedH >= 70 && savedH <= 200 { self.windowHeight = CGFloat(savedH) }
        self.isInitialized = true
    }

    deinit {
        if let token = moveObserverToken {
            NotificationCenter.default.removeObserver(token)
        }
    }

    static var mainScreenVisibleFrame: NSRect {
        (NSScreen.main ?? NSScreen.screens.first)?.visibleFrame ?? NSRect(x: 0, y: 0, width: 1440, height: 900)
    }

    static func makeFloatingPanel<Content: View>(
        rect: NSRect,
        styleMask: NSWindow.StyleMask,
        level: NSWindow.Level,
        hasShadow: Bool,
        movableByBackground: Bool = true,
        allowsKeyWindow: Bool = false,
        cornerRadius: CGFloat = 0,
        rootView: Content
    ) -> DesktopLyricsPanel {
        let newPanel = DesktopLyricsPanel(contentRect: rect, styleMask: styleMask, backing: .buffered, defer: false)
        newPanel.level = level
        newPanel.isOpaque = false
        newPanel.backgroundColor = .clear
        newPanel.hasShadow = hasShadow
        newPanel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        newPanel.isMovableByWindowBackground = movableByBackground
        newPanel.allowsKeyWindow = allowsKeyWindow

        let hostingView = DesktopLyricsHostingView(rootView: rootView)
        hostingView.frame = NSRect(origin: .zero, size: rect.size)
        hostingView.autoresizingMask = [.width, .height]
        hostingView.sizingOptions = []
        if cornerRadius > 0 {
            hostingView.wantsLayer = true
            hostingView.layer?.cornerRadius = cornerRadius
            hostingView.layer?.cornerCurve = .continuous
            hostingView.layer?.masksToBounds = true
        }
        newPanel.contentView = hostingView
        return newPanel
    }

    func setup(playerManager: PlayerManager, themeManager: ThemeManager) {
        guard panel == nil else { return }

        let screenFrame = Self.mainScreenVisibleFrame
        var originX = screenFrame.midX - (windowWidth / 2)
        var originY = screenFrame.minY + 40
        if let savedFrameStr = UserDefaults.standard.string(forKey: "desktop_lyrics_frame") {
            let savedRect = NSRectFromString(savedFrameStr)
            if savedRect.width > 100 && savedRect.height > 50 {
                originX = savedRect.origin.x
                originY = savedRect.origin.y
            }
        }

        let rootView = DesktopLyricsView(manager: self)
            .environment(playerManager)
            .environment(themeManager)
            .environment(LanguageManager.shared)

        let newPanel = Self.makeFloatingPanel(
            rect: NSRect(x: originX, y: originY, width: windowWidth, height: windowHeight),
            styleMask: [.borderless, .resizable, .nonactivatingPanel],
            level: .floating,
            hasShadow: false,
            cornerRadius: 18,
            rootView: rootView
        )
        newPanel.minSize = NSSize(width: 450, height: 70)
        newPanel.maxSize = NSSize(width: 1400, height: 200)

        moveObserverToken = NotificationCenter.default.addObserver(
            forName: NSWindow.didMoveNotification,
            object: newPanel,
            queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated { self?.debouncedSaveFrame() }
        }

        self.panel = newPanel
        updatePanelLockState()
        if isShowing { newPanel.orderFront(nil) }
    }

    // MARK: - Actions

    func toggle() { isShowing.toggle() }
    func lock() { isLocked = true }
    func unlock() { isLocked = false }
    func toggleLock() { isLocked.toggle() }
    func increaseFontSize() { fontSize = min(36.0, fontSize + 2.0) }
    func decreaseFontSize() { fontSize = max(16.0, fontSize - 2.0) }

    func liveResizePanel(newWidth: CGFloat, newHeight: CGFloat) {
        guard let panel, !isLocked else { return }
        let clampedW = max(450, min(1400, newWidth))
        let clampedH = max(70, min(200, newHeight))
        var frame = panel.frame
        frame.origin.y -= (clampedH - frame.height)
        frame.size = CGSize(width: clampedW, height: clampedH)
        panel.setFrame(frame, display: true, animate: false)
    }

    func finishResize() {
        guard let panel else { return }
        self.windowWidth = panel.frame.width
        self.windowHeight = panel.frame.height
        saveCurrentFrame()
    }

    func setWidth(_ width: CGFloat) {
        guard let panel else { return }
        let clampedW = max(450, min(1400, width))
        var frame = panel.frame
        frame.size.width = clampedW
        panel.setFrame(frame, display: true, animate: false)
        self.windowWidth = clampedW
        saveCurrentFrame()
    }

    func debouncedSaveFrame() {
        saveFrameDebounceTimer?.invalidate()
        saveFrameDebounceTimer = Timer.scheduledTimer(withTimeInterval: 0.5, repeats: false) { [weak self] _ in
            MainActor.assumeIsolated { self?.saveCurrentFrame() }
        }
    }

    func saveCurrentFrame() {
        guard let panel else { return }
        UserDefaults.standard.set(NSStringFromRect(panel.frame), forKey: "desktop_lyrics_frame")
    }

    private func updatePanelVisibility() {
        guard let panel else { return }
        if isShowing {
            panel.orderFront(nil)
        } else {
            panel.orderOut(nil)
            closeSettings()
        }
    }
}
