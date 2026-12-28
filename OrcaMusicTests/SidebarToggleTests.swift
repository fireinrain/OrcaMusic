import XCTest
import AppKit
import SwiftUI
@testable import OrcaMusic

final class SidebarToggleTests: XCTestCase {

    // MARK: - SidebarVisibilityPreference

    @MainActor
    func testSidebarVisibilityPreferenceDefaultsToExpandedAndPersistsToggle() {
        let suiteName = "SidebarToggleTests.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suiteName)!
        defer { defaults.removePersistentDomain(forName: suiteName) }

        // 默认展开
        XCTAssertEqual(SidebarVisibilityPreference.load(from: defaults), .all)

        // 切换为收起并持久化
        let collapsed = SidebarVisibilityPreference.toggled(.all)
        XCTAssertEqual(collapsed, .detailOnly)
        SidebarVisibilityPreference.save(collapsed, to: defaults)
        XCTAssertEqual(SidebarVisibilityPreference.load(from: defaults), .detailOnly)

        // 再次切换回展开并持久化
        let expanded = SidebarVisibilityPreference.toggled(collapsed)
        XCTAssertEqual(expanded, .all)
        SidebarVisibilityPreference.save(expanded, to: defaults)
        XCTAssertEqual(SidebarVisibilityPreference.load(from: defaults), .all)
    }

    // MARK: - NSSplitViewItem Configuration

    @MainActor
    func testConfigureSidebarSplitViewItemAllowsCollapseWithFixedWidth() {
        let splitVC = NSSplitViewController()
        let sidebarVC = NSViewController()
        sidebarVC.view = NSView(frame: NSRect(x: 0, y: 0, width: 220, height: 600))
        let detailVC = NSViewController()
        detailVC.view = NSView(frame: NSRect(x: 0, y: 0, width: 860, height: 600))

        let sidebarItem = NSSplitViewItem(sidebarWithViewController: sidebarVC)
        let detailItem = NSSplitViewItem(viewController: detailVC)
        sidebarItem.canCollapse = false
        sidebarItem.canCollapseFromWindowResize = true
        splitVC.addSplitViewItem(sidebarItem)
        splitVC.addSplitViewItem(detailItem)

        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 1080, height: 620),
            styleMask: [.titled, .closable, .resizable],
            backing: .buffered,
            defer: false
        )
        window.contentViewController = splitVC
        window.layoutIfNeeded()

        // 在已激活布局约束的真实 NSSplitViewController 上应用配置并反复折叠/展开，确保不会触发 priority:1000 异常
        WindowToolbarAccessor.configureSidebarSplitViewItem(sidebarItem)
        window.layoutIfNeeded()

        XCTAssertEqual(sidebarItem.minimumThickness, 220)
        XCTAssertEqual(sidebarItem.maximumThickness, 220)
        XCTAssertEqual(sidebarItem.holdingPriority, WindowToolbarAccessor.sidebarHoldingPriority)
        XCTAssertLessThan(sidebarItem.holdingPriority.rawValue, NSLayoutConstraint.Priority.required.rawValue)
        XCTAssertGreaterThan(sidebarItem.holdingPriority.rawValue, NSLayoutConstraint.Priority.defaultLow.rawValue)
        XCTAssertFalse(sidebarItem.canCollapse)
        XCTAssertFalse(sidebarItem.canCollapseFromWindowResize)

        sidebarItem.isCollapsed = true
        window.layoutIfNeeded()
        XCTAssertTrue(sidebarItem.isCollapsed)

        sidebarItem.isCollapsed = false
        window.layoutIfNeeded()
        XCTAssertFalse(sidebarItem.isCollapsed)
    }

    // MARK: - WindowTitlebarMetrics

    @MainActor
    func testTitlebarMetricsAlignsWithTrafficLightsInNormalAndFullScreenModes() {
        // 标准 38pt 标题栏（红绿灯中心距离顶部 19pt，绿色按钮右边界 68pt）
        let windowHeight: CGFloat = 800
        let zoomRect = NSRect(x: 56, y: windowHeight - 25, width: 12, height: 12) // midY = 781 -> centerFromTop = 19
        let metrics = WindowTitlebarMetrics.compute(
            zoomButtonRect: zoomRect,
            windowHeight: windowHeight,
            isFullScreen: false
        )

        XCTAssertEqual(metrics.toggleLeading, 80) // 68 + 12
        XCTAssertEqual(metrics.toggleTop, 6)      // 19 - 26/2
        XCTAssertEqual(metrics.collapsedTopInset, 38) // 6 + 26 + 6

        // 全屏模式下隐藏红绿灯，自动收敛到紧凑左侧边距
        let fullScreenMetrics = WindowTitlebarMetrics.compute(
            zoomButtonRect: zoomRect,
            windowHeight: windowHeight,
            isFullScreen: true
        )
        XCTAssertEqual(fullScreenMetrics, .fullScreen)
        XCTAssertEqual(fullScreenMetrics.toggleLeading, 14)

        // 缺省或无效 rect 回退到默认度量
        let fallback = WindowTitlebarMetrics.compute(
            zoomButtonRect: nil,
            windowHeight: windowHeight,
            isFullScreen: false
        )
        XCTAssertEqual(fallback, WindowTitlebarMetrics())
    }
}
