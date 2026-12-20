import AppKit
import SwiftUI

// MARK: - MenuBarIconManager Popover & Window Management

extension MenuBarIconManager: NSPopoverDelegate {
    @objc func handleStatusBarClick(_ sender: NSStatusBarButton) {
        guard let pop = popover, let button = statusItem?.button else { return }
        if pop.isShown {
            closePopover(sender)
        } else {
            showPopover(button: button)
        }
    }

    func showPopover(button: NSStatusBarButton) {
        guard let pop = popover else { return }
        // 懒加载 MenuBarView，仅在弹出时挂载 SwiftUI 视图树
        if pop.contentViewController == nil, let factory = popoverRootViewFactory {
            pop.contentViewController = NSHostingController(rootView: factory())
        }
        pop.show(relativeTo: button.bounds, of: button, preferredEdge: .minY)
    }

    func closePopover(_ sender: Any?) {
        popover?.performClose(sender)
        stopEventMonitor()
    }

    func configurePopoverWindow() {
        guard let window = popover?.contentViewController?.view.window else { return }
        window.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        window.level = .popUpMenu
        window.orderFrontRegardless()
        window.makeKey()
    }

    func startEventMonitor() {
        stopEventMonitor()
        eventMonitor = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown]) { [weak self] _ in
            guard let self, let pop = self.popover, pop.isShown else { return }
            if let button = self.statusItem?.button, let window = button.window {
                let buttonScreenRect = window.convertToScreen(button.convert(button.bounds, to: nil))
                if buttonScreenRect.contains(NSEvent.mouseLocation) { return }
            }
            pop.performClose(nil)
            self.stopEventMonitor()
        }
    }

    func stopEventMonitor() {
        if let monitor = eventMonitor {
            NSEvent.removeMonitor(monitor)
            eventMonitor = nil
        }
    }

    func popoverWillShow(_ notification: Notification) {
        configurePopoverWindow()
    }

    func popoverDidShow(_ notification: Notification) {
        configurePopoverWindow()
        startEventMonitor()
    }

    func popoverDidClose(_ notification: Notification) {
        stopEventMonitor()
        // 关闭即卸载 NSHostingController，彻底阻断后台 4Hz/1Hz 进度观察与重绘
        popover?.contentViewController = nil
    }
}
