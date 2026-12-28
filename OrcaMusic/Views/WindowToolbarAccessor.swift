//
//  WindowToolbarAccessor.swift
//  OrcaMusic
//
//  Created by go love on 11/2/26.
//

import AppKit
import SwiftUI

/// 窗口标题栏与红绿灯几何度量，用于将侧边栏切换按钮精确对齐到红绿灯右侧并适配全屏模式
struct WindowTitlebarMetrics: Equatable, Sendable {
    static let toggleButtonWidth: CGFloat = 28
    static let toggleButtonHeight: CGFloat = 26

    var toggleLeading: CGFloat = 78
    var toggleTop: CGFloat = 10
    var collapsedTopInset: CGFloat = 42

    static let fullScreen = WindowTitlebarMetrics(
        toggleLeading: 14,
        toggleTop: 10,
        collapsedTopInset: 42
    )

    static func compute(
        zoomButtonRect: NSRect?,
        windowHeight: CGFloat,
        isFullScreen: Bool
    ) -> WindowTitlebarMetrics {
        guard !isFullScreen else {
            return .fullScreen
        }
        guard let zoomRect = zoomButtonRect,
              zoomRect.width > 0,
              zoomRect.maxX > 0,
              windowHeight > 0 else {
            return WindowTitlebarMetrics()
        }

        let leading = max(72, ceil(zoomRect.maxX) + 12)
        let centerYFromTop = windowHeight - zoomRect.midY
        let top = max(2, round(centerYFromTop - toggleButtonHeight / 2))
        let collapsedInset = max(36, ceil(top + toggleButtonHeight + 6))

        return WindowTitlebarMetrics(
            toggleLeading: leading,
            toggleTop: top,
            collapsedTopInset: collapsedInset
        )
    }

    @MainActor
    static func measure(window: NSWindow) -> WindowTitlebarMetrics {
        let isFullScreen = window.styleMask.contains(.fullScreen)
        guard !isFullScreen,
              let zoomButton = window.standardWindowButton(.zoomButton),
              !zoomButton.isHidden else {
            return isFullScreen ? .fullScreen : WindowTitlebarMetrics()
        }

        let zoomRectInWindow = zoomButton.convert(zoomButton.bounds, to: nil)
        return compute(
            zoomButtonRect: zoomRectInWindow,
            windowHeight: window.frame.height,
            isFullScreen: false
        )
    }
}

/// Window Toolbar Accessor: 清除系统默认的 sidebar toggle 按钮，配置侧边栏展开/收起支持，并同步标题栏几何度量与初始键盘焦点
struct WindowToolbarAccessor: NSViewRepresentable {
    var accentColor: Color? = nil
    var scrollerRefreshKey: String = ""
    var onVisibilityChanged: ((Bool) -> Void)?
    var onTitlebarMetricsChanged: ((WindowTitlebarMetrics) -> Void)?

    func makeCoordinator() -> Coordinator {
        Coordinator()
    }

    @MainActor
    class Coordinator {
        var didClearInitialFocus = false
        var isConfigured = false
        var visibilityObserver: NSViewWindowVisibilityObserver?
        var lastReportedMetrics: WindowTitlebarMetrics?
        var lastScrollerRefreshKey: String?
        var onTitlebarMetricsChanged: ((WindowTitlebarMetrics) -> Void)?
        private weak var observedWindow: NSWindow?
        private nonisolated(unsafe) var windowObserverTokens: [NSObjectProtocol] = []
        private nonisolated(unsafe) var pendingScrollerRefresh: DispatchWorkItem?

        func observeTitlebarChanges(for window: NSWindow?) {
            guard observedWindow !== window else {
                refreshMetrics(for: window)
                return
            }

            removeWindowObservers()
            observedWindow = window

            guard let window else { return }

            let center = NotificationCenter.default
            let names: [Notification.Name] = [
                NSWindow.didEnterFullScreenNotification,
                NSWindow.didExitFullScreenNotification,
                NSWindow.didResizeNotification
            ]
            for name in names {
                let token = center.addObserver(forName: name, object: window, queue: .main) { [weak self, weak window] _ in
                    MainActor.assumeIsolated {
                        guard let self, let window else { return }
                        self.refreshMetrics(for: window)
                        // 退出全屏时系统红绿灯可能延迟一帧恢复布局，追加一次主线程刷新
                        if name == NSWindow.didExitFullScreenNotification {
                            DispatchQueue.main.async { [weak self, weak window] in
                                guard let self, let window else { return }
                                self.refreshMetrics(for: window)
                            }
                        }
                    }
                }
                windowObserverTokens.append(token)
            }

            refreshMetrics(for: window)
        }

        func refreshMetrics(for window: NSWindow?) {
            guard let window else { return }
            let metrics = WindowTitlebarMetrics.measure(window: window)
            guard metrics != lastReportedMetrics else { return }
            lastReportedMetrics = metrics
            onTitlebarMetricsChanged?(metrics)
        }

        func scheduleScrollerRefresh(for window: NSWindow?) {
            pendingScrollerRefresh?.cancel()
            pendingScrollerRefresh = nil

            DispatchQueue.main.async { [weak window] in
                MainActor.assumeIsolated {
                    ThinScrollerConfigurator.shared.applyOverlayStyle(in: window?.contentView)
                }
            }

            let workItem = DispatchWorkItem { [weak window] in
                MainActor.assumeIsolated {
                    ThinScrollerConfigurator.shared.applyOverlayStyle(in: window?.contentView)
                }
            }
            pendingScrollerRefresh = workItem
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.15, execute: workItem)
        }

        private func removeWindowObservers() {
            for token in windowObserverTokens {
                NotificationCenter.default.removeObserver(token)
            }
            windowObserverTokens.removeAll()
        }

        deinit {
            pendingScrollerRefresh?.cancel()
            for token in windowObserverTokens {
                NotificationCenter.default.removeObserver(token)
            }
        }
    }

    private final class AccessorHostView: NSView {
        var onMoveToWindow: ((NSWindow?) -> Void)?

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            onMoveToWindow?(window)
        }
    }

    func makeNSView(context: Context) -> NSView {
        ThinScrollerConfigurator.shared.configureIfNeeded()
        ThinScrollerConfigurator.shared.updateAccentColor(
            NSColor(accentColor ?? ThemeManager.shared.accentColor),
            in: nil
        )
        context.coordinator.lastScrollerRefreshKey = scrollerRefreshKey

        let view = AccessorHostView()
        context.coordinator.onTitlebarMetricsChanged = onTitlebarMetricsChanged
        let observer = NSViewWindowVisibilityObserver(view: view) { visible in
            onVisibilityChanged?(visible)
        }
        context.coordinator.visibilityObserver = observer
        view.onMoveToWindow = { window in
            observer.updateWindowObservers()
            DispatchQueue.main.async {
                configureWindow(window, coordinator: context.coordinator)
            }
        }
        DispatchQueue.main.async {
            observer.updateWindowObservers()
            configureWindow(view.window, coordinator: context.coordinator)
        }
        return view
    }

    func updateNSView(_ nsView: NSView, context: Context) {
        context.coordinator.onTitlebarMetricsChanged = onTitlebarMetricsChanged
        ThinScrollerConfigurator.shared.updateAccentColor(
            NSColor(accentColor ?? ThemeManager.shared.accentColor),
            in: nsView.window?.contentView
        )
        if context.coordinator.lastScrollerRefreshKey != scrollerRefreshKey {
            context.coordinator.lastScrollerRefreshKey = scrollerRefreshKey
            context.coordinator.scheduleScrollerRefresh(for: nsView.window)
        }
        guard !context.coordinator.isConfigured else { return }
        DispatchQueue.main.async {
            configureWindow(nsView.window, coordinator: context.coordinator)
        }
    }

    static let sidebarHoldingPriority = NSLayoutConstraint.Priority(260)

    static func configureSidebarSplitViewItem(_ sidebarItem: NSSplitViewItem) {
        sidebarItem.minimumThickness = 220
        sidebarItem.maximumThickness = 220
        // 必须严格小于 .required (1000) 且高于详情栏默认优先级 (.defaultLow = 250)，
        // 否则在已激活的 NSSplitView 约束上折叠/展开或修改优先级会触发 NSLayoutConstraint priority:1000 异常。
        sidebarItem.holdingPriority = sidebarHoldingPriority
        sidebarItem.canCollapse = false
        sidebarItem.canCollapseFromWindowResize = false
    }

    private func configureWindow(_ window: NSWindow?, coordinator: Coordinator) {
        guard let window = window else { return }

        window.titlebarAppearsTransparent = true
        window.styleMask.insert(.fullSizeContentView)

        // 从 NSToolbar 中移除系统默认的边栏切换按钮（改由 SwiftUI 自定义按钮接管，确保全屏歌词等场景下视觉一致）
        if let toolbar = window.toolbar {
            for (index, item) in toolbar.items.enumerated().reversed() {
                let id = item.itemIdentifier.rawValue
                if item.itemIdentifier == .toggleSidebar ||
                   id.contains("toggleSidebar") ||
                   id.contains("sidebarToggle") {
                    toolbar.removeItem(at: index)
                }
            }
        }

        // 查找底层 NSSplitView 与 NSSplitViewController，固定展开宽度并允许用户主动折叠/展开侧边栏
        if let splitView = findSplitView(in: window.contentView) {
            let splitVC = (splitView.delegate as? NSSplitViewController)
                ?? findSplitViewController(in: window.contentViewController)
            if let sidebarItem = splitVC?.splitViewItems.first {
                Self.configureSidebarSplitViewItem(sidebarItem)
                coordinator.isConfigured = true
            }
        }

        // 同步红绿灯与标题栏度量，用于定位自定义侧边栏展开/收起按钮
        coordinator.observeTitlebarChanges(for: window)

        // 3. 使用公开 AppKit API 为窗口内所有 NSScrollView 统一设置现代浮层滚动条样式
        ThinScrollerConfigurator.shared.applyOverlayStyle(in: window.contentView)

        // 启动时避免抢占焦点，但保留正常键盘交互链路
        window.initialFirstResponder = nil
        if !coordinator.didClearInitialFocus {
            coordinator.didClearInitialFocus = true
            DispatchQueue.main.async {
                window.makeFirstResponder(nil)
            }
        }
    }

    private func findSplitView(in view: NSView?) -> NSSplitView? {
        guard let view = view else { return nil }
        if let split = view as? NSSplitView {
            return split
        }
        for child in view.subviews {
            if let found = findSplitView(in: child) {
                return found
            }
        }
        return nil
    }

    private func findSplitViewController(in viewController: NSViewController?) -> NSSplitViewController? {
        guard let viewController = viewController else { return nil }
        if let split = viewController as? NSSplitViewController {
            return split
        }
        for child in viewController.children {
            if let found = findSplitViewController(in: child) {
                return found
            }
        }
        return nil
    }
}

/// 淡雅无轨浮层滚动条：仅使用公开 AppKit `NSScroller` 子类机制（`isCompatibleWithOverlayScrollers` + `drawKnob()` + `drawKnobSlot(in:highlight:)`），
/// 隐藏背景轨道框，并将滑块着色为与主题氛围背景柔和融合的低不透明度胶囊。
@MainActor
final class SubtleOverlayScroller: NSScroller {
    override class var isCompatibleWithOverlayScrollers: Bool {
        self == SubtleOverlayScroller.self
    }

    var accentColor: NSColor = .controlAccentColor {
        didSet {
            guard !Self.areColorsApproximatelyEqual(oldValue, accentColor) else { return }
            needsDisplay = true
        }
    }

    private var isPointerHovering = false
    private var hoverTrackingArea: NSTrackingArea?

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let hoverTrackingArea {
            removeTrackingArea(hoverTrackingArea)
        }
        let area = NSTrackingArea(
            rect: .zero,
            options: [.mouseEnteredAndExited, .activeInKeyWindow, .inVisibleRect],
            owner: self,
            userInfo: nil
        )
        addTrackingArea(area)
        hoverTrackingArea = area
    }

    override func mouseEntered(with event: NSEvent) {
        super.mouseEntered(with: event)
        if !isPointerHovering {
            isPointerHovering = true
            needsDisplay = true
        }
    }

    override func mouseExited(with event: NSEvent) {
        super.mouseExited(with: event)
        if isPointerHovering {
            isPointerHovering = false
            needsDisplay = true
        }
    }

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        needsDisplay = true
    }

    static func pillRect(for rawKnobRect: NSRect, isVertical: Bool) -> NSRect {
        guard !rawKnobRect.isEmpty, rawKnobRect.width > 0, rawKnobRect.height > 0 else {
            return .zero
        }
        if isVertical {
            let dx: CGFloat = rawKnobRect.width > 5.0 ? 0.75 : 0
            let dy: CGFloat = rawKnobRect.height > 14.0 ? 1.0 : 0
            return rawKnobRect.insetBy(dx: dx, dy: dy)
        } else {
            let dx: CGFloat = rawKnobRect.width > 14.0 ? 1.0 : 0
            let dy: CGFloat = rawKnobRect.height > 5.0 ? 0.75 : 0
            return rawKnobRect.insetBy(dx: dx, dy: dy)
        }
    }

    static func resolvedKnobColor(
        appearance: NSAppearance,
        accentColor: NSColor,
        isHoveredOrActive: Bool,
        increaseContrast: Bool = false
    ) -> NSColor {
        let match = appearance.bestMatch(from: [.darkAqua, .vibrantDark, .aqua, .vibrantLight])
        let isDark = (match == .darkAqua || match == .vibrantDark)

        let base = isDark
            ? NSColor(srgbRed: 1.0, green: 1.0, blue: 1.0, alpha: 1.0)
            : NSColor(srgbRed: 0.20, green: 0.21, blue: 0.24, alpha: 1.0)

        let tinted: NSColor
        if let srgbAccent = accentColor.usingColorSpace(.sRGB),
           let blended = base.blended(withFraction: 0.22, of: srgbAccent) {
            tinted = blended
        } else {
            tinted = base
        }

        var alpha: CGFloat = isDark
            ? (isHoveredOrActive ? 0.34 : 0.18)
            : (isHoveredOrActive ? 0.30 : 0.15)
        if increaseContrast {
            alpha = min(0.65, alpha + 0.14)
        }
        return tinted.withAlphaComponent(alpha)
    }

    override func drawKnobSlot(in slotRect: NSRect, highlight flag: Bool) {
        // 保持轨道槽完全透明，避免出现突兀的灰底框，使滚动条与背景自然融合
    }

    override func drawKnob() {
        let rawKnobRect = rect(for: .knob)
        let isVertical = bounds.height >= bounds.width
        let knobRect = Self.pillRect(for: rawKnobRect, isVertical: isVertical)
        guard !knobRect.isEmpty, knobRect.width > 0, knobRect.height > 0 else { return }

        let thickness = isVertical ? rawKnobRect.width : rawKnobRect.height
        let isHoveredOrActive = isPointerHovering || hitPart == .knob || thickness >= 8.5

        let color = Self.resolvedKnobColor(
            appearance: effectiveAppearance,
            accentColor: accentColor,
            isHoveredOrActive: isHoveredOrActive,
            increaseContrast: NSWorkspace.shared.accessibilityDisplayShouldIncreaseContrast
        )
        color.setFill()
        let radius = min(knobRect.width, knobRect.height) / 2.0
        NSBezierPath(roundedRect: knobRect, xRadius: radius, yRadius: radius).fill()
    }

    private static func areColorsApproximatelyEqual(_ lhs: NSColor, _ rhs: NSColor) -> Bool {
        guard let c1 = lhs.usingColorSpace(.sRGB),
              let c2 = rhs.usingColorSpace(.sRGB) else {
            return lhs == rhs
        }
        return abs(c1.redComponent - c2.redComponent) < 0.001
            && abs(c1.greenComponent - c2.greenComponent) < 0.001
            && abs(c1.blueComponent - c2.blueComponent) < 0.001
            && abs(c1.alphaComponent - c2.alphaComponent) < 0.001
    }
}

/// 滚动条样式管理器：仅使用公开 AppKit API（`NSScrollView.scrollerStyle = .overlay` 与 `SubtleOverlayScroller`），
/// 彻底移除对私有 `NSScrollerImp` 类及私有 Selector 的运行时 Method Swizzling，确保系统升级稳定性。
@MainActor
final class ThinScrollerConfigurator {
    static let shared = ThinScrollerConfigurator()

    private var currentAccentColor: NSColor = NSColor(ThemeManager.shared.accentColor)
    private var didInstallObservers = false
    private let configuredScrollViews = NSHashTable<NSScrollView>.weakObjects()
    private nonisolated(unsafe) var observerTokens: [NSObjectProtocol] = []

    deinit {
        for token in observerTokens {
            NotificationCenter.default.removeObserver(token)
        }
    }

    func configureIfNeeded() {
        guard ProcessInfo.processInfo.environment["XCODE_RUNNING_FOR_PREVIEWS"] != "1" else { return }
        guard !didInstallObservers else { return }
        didInstallObservers = true

        let center = NotificationCenter.default

        let liveScrollToken = center.addObserver(
            forName: NSScrollView.willStartLiveScrollNotification,
            object: nil,
            queue: .main
        ) { [weak self] notification in
            let scrollView = notification.object as? NSScrollView
            MainActor.assumeIsolated {
                guard let self, let scrollView else { return }
                self.configure(scrollView)
            }
        }
        observerTokens.append(liveScrollToken)

        let popoverToken = center.addObserver(
            forName: NSPopover.didShowNotification,
            object: nil,
            queue: .main
        ) { [weak self] notification in
            let popover = notification.object as? NSPopover
            MainActor.assumeIsolated {
                guard let self, let view = popover?.contentViewController?.view else { return }
                self.applyOverlayStyle(in: view)
            }
        }
        observerTokens.append(popoverToken)

        let styleToken = center.addObserver(
            forName: NSScroller.preferredScrollerStyleDidChangeNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self else { return }
                self.configuredScrollViews.removeAllObjects()
                for window in NSApp?.windows ?? [] {
                    self.applyOverlayStyle(in: window.contentView)
                }
            }
        }
        observerTokens.append(styleToken)
    }

    func configure(_ scrollView: NSScrollView) {
        if scrollView.scrollerStyle == .overlay && configuredScrollViews.contains(scrollView) {
            return
        }

        if scrollView.scrollerStyle != .overlay {
            scrollView.scrollerStyle = .overlay
        }
        if scrollView.hasVerticalScroller {
            installOrUpdateScroller(current: scrollView.verticalScroller, in: scrollView) {
                scrollView.verticalScroller = $0
            }
        }
        if scrollView.hasHorizontalScroller {
            installOrUpdateScroller(current: scrollView.horizontalScroller, in: scrollView) {
                scrollView.horizontalScroller = $0
            }
        }
        configuredScrollViews.add(scrollView)
    }

    func applyOverlayStyle(in rootView: NSView?) {
        guard let rootView else { return }
        if let scrollView = rootView as? NSScrollView {
            configure(scrollView)
        }
        for subview in rootView.subviews {
            applyOverlayStyle(in: subview)
        }
    }

    func updateAccentColor(_ color: NSColor, in rootView: NSView?) {
        currentAccentColor = color
        if let rootView {
            propagateAccentColor(color, in: rootView)
        } else {
            for window in NSApp?.windows ?? [] {
                if let contentView = window.contentView {
                    propagateAccentColor(color, in: contentView)
                }
            }
        }
    }

    private func installOrUpdateScroller(
        current: NSScroller?,
        in scrollView: NSScrollView,
        assign: (SubtleOverlayScroller) -> Void
    ) {
        if let existing = current as? SubtleOverlayScroller {
            existing.accentColor = currentAccentColor
            return
        }
        let scroller = SubtleOverlayScroller(frame: current?.frame ?? .zero)
        scroller.controlSize = current?.controlSize ?? .regular
        scroller.doubleValue = current?.doubleValue ?? 0
        scroller.knobProportion = current?.knobProportion ?? 0
        scroller.accentColor = currentAccentColor
        assign(scroller)
        scrollView.scrollerStyle = .overlay
        scrollView.reflectScrolledClipView(scrollView.contentView)
    }

    private func propagateAccentColor(_ color: NSColor, in rootView: NSView) {
        if let scroller = rootView as? SubtleOverlayScroller {
            scroller.accentColor = color
        }
        if let scrollView = rootView as? NSScrollView {
            (scrollView.verticalScroller as? SubtleOverlayScroller)?.accentColor = color
            (scrollView.horizontalScroller as? SubtleOverlayScroller)?.accentColor = color
        }
        for subview in rootView.subviews {
            propagateAccentColor(color, in: subview)
        }
    }
}
