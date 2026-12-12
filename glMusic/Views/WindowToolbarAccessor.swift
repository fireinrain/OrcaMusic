//
//  WindowToolbarAccessor.swift
//  glMusic
//
//  Created by go love on 11/2/26.
//

import AppKit
import SwiftUI

/// Window Toolbar Accessor: 清除系统默认的 sidebar toggle 按钮，并优化窗口样式与初始键盘焦点
struct WindowToolbarAccessor: NSViewRepresentable {
    var onVisibilityChanged: ((Bool) -> Void)?

    func makeCoordinator() -> Coordinator {
        Coordinator()
    }

    class Coordinator {
        var didClearInitialFocus = false
        var isConfigured = false
        var visibilityObserver: NSViewWindowVisibilityObserver?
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
        let view = AccessorHostView()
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
        guard !context.coordinator.isConfigured else { return }
        DispatchQueue.main.async {
            configureWindow(nsView.window, coordinator: context.coordinator)
        }
    }

    private func configureWindow(_ window: NSWindow?, coordinator: Coordinator) {
        guard let window = window else { return }

        window.titlebarAppearsTransparent = true
        window.styleMask.insert(.fullSizeContentView)

        // 从 NSToolbar 中移除任何边栏切换按钮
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

        // 查找底层 NSSplitView 与 NSSplitViewController 并固定侧边栏尺寸
        if let splitView = findSplitView(in: window.contentView) {
            // 使用 AppKit 公共 API 限制侧栏尺寸并禁止折叠。
            let splitVC = (splitView.delegate as? NSSplitViewController)
                ?? findSplitViewController(in: window.contentViewController)
            if let sidebarItem = splitVC?.splitViewItems.first {
                sidebarItem.minimumThickness = 220
                sidebarItem.maximumThickness = 220
                sidebarItem.holdingPriority = .required
                sidebarItem.canCollapse = false
                sidebarItem.canCollapseFromWindowResize = false
                coordinator.isConfigured = true
            }
        }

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

/// 滚动条样式管理器：仅使用公开 AppKit `NSScrollView.scrollerStyle = .overlay` API，
/// 彻底移除对私有 `NSScrollerImp` 类及私有 Selector 的运行时 Method Swizzling，确保系统升级稳定性。
@MainActor
final class ThinScrollerConfigurator {
    static let shared = ThinScrollerConfigurator()

    func configureIfNeeded() {
        // 保持启动兼容入口；具体样式由窗口挂载后的 `applyOverlayStyle(in:)` 统一设置
    }

    func applyOverlayStyle(in rootView: NSView?) {
        guard let rootView else { return }
        if let scrollView = rootView as? NSScrollView, scrollView.scrollerStyle != .overlay {
            scrollView.scrollerStyle = .overlay
        }
        for subview in rootView.subviews {
            applyOverlayStyle(in: subview)
        }
    }
}
