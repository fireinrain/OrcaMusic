//
//  HorizontalCarouselContainer.swift
//  OrcaMusic
//

import AppKit
import SwiftUI

/// 非响应式滚动几何存储，避免横向滚动期间每帧触发 @State 重绘导致卡顿
private final class ScrollGeometryBox {
    var offsetX: CGFloat = 0
    var contentWidth: CGFloat = 0
    var containerWidth: CGFloat = 0
}

/// 仿 Apple Music 的横向滚动容器：两端带半透明胶囊左/右翻页箭头，仅在悬停且对应方向可滚动时显示
struct HorizontalCarouselContainer<Content: View>: View {
    var stepFraction: CGFloat = 0.78
    var arrowVerticalOffset: CGFloat = 0
    @ViewBuilder let content: () -> Content

    var body: some View {
        if #available(macOS 15.0, *) {
            ModernHorizontalCarouselContainer(
                stepFraction: stepFraction,
                arrowVerticalOffset: arrowVerticalOffset,
                content: content
            )
        } else {
            LegacyHorizontalCarouselContainer(
                stepFraction: stepFraction,
                arrowVerticalOffset: arrowVerticalOffset,
                content: content
            )
        }
    }
}

@available(macOS 15.0, *)
private struct ModernHorizontalCarouselContainer<Content: View>: View {
    var stepFraction: CGFloat = 0.78
    var arrowVerticalOffset: CGFloat = 0
    @ViewBuilder let content: () -> Content

    @State private var scrollPosition = ScrollPosition(x: 0)
    @State private var geometry = ScrollGeometryBox()
    @State private var canScrollLeft = false
    @State private var canScrollRight = false
    @State private var isHovering = false

    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            content()
        }
        .scrollPosition($scrollPosition)
        .onScrollGeometryChange(for: Bool.self) { geo in
            geometry.offsetX = geo.contentOffset.x
            geometry.contentWidth = geo.contentSize.width
            geometry.containerWidth = geo.containerSize.width
            return geo.contentOffset.x > 4
        } action: { _, new in
            if canScrollLeft != new { canScrollLeft = new }
        }
        .onScrollGeometryChange(for: Bool.self) { geo in
            geo.contentSize.width - geo.containerSize.width - geo.contentOffset.x > 4
        } action: { _, new in
            if canScrollRight != new { canScrollRight = new }
        }
        .overlay(alignment: .leading) {
            if canScrollLeft {
                CarouselArrowButton(systemName: "chevron.compact.left") {
                    let target = max(0, geometry.offsetX - geometry.containerWidth * stepFraction)
                    withAnimation(.easeInOut(duration: 0.3)) {
                        scrollPosition.scrollTo(x: target)
                    }
                }
                .padding(.leading, 8)
                .offset(y: arrowVerticalOffset)
                .opacity(isHovering ? 1 : 0)
                .allowsHitTesting(isHovering)
            }
        }
        .overlay(alignment: .trailing) {
            if canScrollRight {
                CarouselArrowButton(systemName: "chevron.compact.right") {
                    let maxOffset = max(0, geometry.contentWidth - geometry.containerWidth)
                    let target = min(maxOffset, geometry.offsetX + geometry.containerWidth * stepFraction)
                    withAnimation(.easeInOut(duration: 0.3)) {
                        scrollPosition.scrollTo(x: target)
                    }
                }
                .padding(.trailing, 8)
                .offset(y: arrowVerticalOffset)
                .opacity(isHovering ? 1 : 0)
                .allowsHitTesting(isHovering)
            }
        }
        .onHover { hovering in
            withAnimation(.easeInOut(duration: 0.15)) {
                isHovering = hovering
            }
        }
    }
}

// MARK: - macOS 14 Fallback

@MainActor
private final class LegacyScrollProxy {
    weak var scrollView: NSScrollView?

    func scroll(toX x: CGFloat) {
        guard let scrollView, let documentView = scrollView.documentView else { return }
        let clipView = scrollView.contentView
        let maxX = max(0, documentView.frame.width - clipView.bounds.width)
        let target = min(max(0, x), maxX)
        NSAnimationContext.runAnimationGroup { context in
            context.duration = 0.3
            context.allowsImplicitAnimation = true
            clipView.animator().setBoundsOrigin(NSPoint(x: target, y: clipView.bounds.origin.y))
        } completionHandler: { [weak scrollView] in
            if let scrollView {
                scrollView.reflectScrolledClipView(scrollView.contentView)
            }
        }
    }
}

/// 直接在 NSScrollView 层监听滚动与内容尺寸变化，避免 SwiftUI GeometryReader/PreferenceKey 在每帧滚动时
/// 触发额外布局与视图求值；只有内容高度或左右箭头可用状态真正变化时才写入 @State。
private struct LegacyScrollViewAccessor: NSViewRepresentable {
    let onResolve: (NSScrollView) -> Void
    let onGeometryChange: (_ offsetX: CGFloat, _ contentWidth: CGFloat, _ containerWidth: CGFloat, _ contentHeight: CGFloat) -> Void

    func makeCoordinator() -> Coordinator { Coordinator() }

    func makeNSView(context: Context) -> Viewer {
        let view = Viewer()
        let coordinator = context.coordinator
        view.onResolve = { [weak coordinator] scrollView in
            coordinator?.attach(to: scrollView)
        }
        return view
    }

    func updateNSView(_ nsView: Viewer, context: Context) {
        context.coordinator.onGeometryChange = onGeometryChange
        let coordinator = context.coordinator
        nsView.onResolve = { [weak coordinator] scrollView in
            coordinator?.attach(to: scrollView)
        }
        nsView.resolve()
    }

    final class Viewer: NSView {
        var onResolve: ((NSScrollView) -> Void)?
        private weak var resolvedScrollView: NSScrollView?

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            resolve()
        }

        override func viewDidMoveToSuperview() {
            super.viewDidMoveToSuperview()
            resolve()
        }

        func resolve() {
            DispatchQueue.main.async { [weak self] in
                guard let self, let scrollView = self.enclosingScrollView else { return }
                guard self.resolvedScrollView !== scrollView else { return }
                self.resolvedScrollView = scrollView
                self.onResolve?(scrollView)
            }
        }
    }

    final class Coordinator {
        var onGeometryChange: ((_ offsetX: CGFloat, _ contentWidth: CGFloat, _ containerWidth: CGFloat, _ contentHeight: CGFloat) -> Void)?

        private weak var scrollView: NSScrollView?
        private weak var observedDocumentView: NSView?
        private var boundsToken: NSObjectProtocol?
        private var scrollViewFrameToken: NSObjectProtocol?
        private var documentFrameToken: NSObjectProtocol?

        deinit {
            removeObservers()
        }

        func attach(to scrollView: NSScrollView) {
            guard self.scrollView !== scrollView else {
                refresh()
                return
            }
            removeObservers()
            self.scrollView = scrollView

            scrollView.postsFrameChangedNotifications = true
            scrollView.contentView.postsBoundsChangedNotifications = true

            boundsToken = NotificationCenter.default.addObserver(
                forName: NSView.boundsDidChangeNotification,
                object: scrollView.contentView,
                queue: .main
            ) { [weak self] _ in
                self?.refresh()
            }
            scrollViewFrameToken = NotificationCenter.default.addObserver(
                forName: NSView.frameDidChangeNotification,
                object: scrollView,
                queue: .main
            ) { [weak self] _ in
                self?.refresh()
            }

            observeDocumentView(scrollView.documentView)
            refresh()
        }

        func refresh() {
            guard let scrollView, let documentView = scrollView.documentView else { return }
            if observedDocumentView !== documentView {
                observeDocumentView(documentView)
            }
            let clipView = scrollView.contentView
            let offsetX = max(0, clipView.bounds.origin.x)
            let containerWidth = clipView.bounds.width
            let contentWidth = documentView.frame.width
            let contentHeight = documentView.frame.height
            onGeometryChange?(offsetX, contentWidth, containerWidth, contentHeight)
        }

        private func observeDocumentView(_ documentView: NSView?) {
            if let documentFrameToken {
                NotificationCenter.default.removeObserver(documentFrameToken)
                self.documentFrameToken = nil
            }
            observedDocumentView = documentView
            guard let documentView else { return }
            documentView.postsFrameChangedNotifications = true
            documentFrameToken = NotificationCenter.default.addObserver(
                forName: NSView.frameDidChangeNotification,
                object: documentView,
                queue: .main
            ) { [weak self] _ in
                self?.refresh()
            }
        }

        private func removeObservers() {
            if let boundsToken { NotificationCenter.default.removeObserver(boundsToken) }
            if let scrollViewFrameToken { NotificationCenter.default.removeObserver(scrollViewFrameToken) }
            if let documentFrameToken { NotificationCenter.default.removeObserver(documentFrameToken) }
            boundsToken = nil
            scrollViewFrameToken = nil
            documentFrameToken = nil
            observedDocumentView = nil
        }
    }
}

private struct LegacyHorizontalCarouselContainer<Content: View>: View {
    var stepFraction: CGFloat = 0.78
    var arrowVerticalOffset: CGFloat = 0
    @ViewBuilder let content: () -> Content

    @State private var geometry = ScrollGeometryBox()
    @State private var contentHeight: CGFloat = 0
    @State private var canScrollLeft = false
    @State private var canScrollRight = false
    @State private var isHovering = false
    @State private var scrollProxy = LegacyScrollProxy()

    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            content()
                .background(
                    LegacyScrollViewAccessor(
                        onResolve: { scrollView in
                            scrollProxy.scrollView = scrollView
                        },
                        onGeometryChange: { offsetX, contentWidth, containerWidth, height in
                            geometry.offsetX = offsetX
                            geometry.contentWidth = contentWidth
                            geometry.containerWidth = containerWidth
                            if height > 0, abs(contentHeight - height) > 0.5 {
                                contentHeight = height
                            }
                            refreshArrowState()
                        }
                    )
                )
        }
        .frame(height: contentHeight > 0 ? contentHeight : nil)
        .overlay(alignment: .leading) {
            if canScrollLeft {
                CarouselArrowButton(systemName: "chevron.compact.left") {
                    let target = max(0, geometry.offsetX - geometry.containerWidth * stepFraction)
                    scrollProxy.scroll(toX: target)
                }
                .padding(.leading, 8)
                .offset(y: arrowVerticalOffset)
                .opacity(isHovering ? 1 : 0)
                .allowsHitTesting(isHovering)
            }
        }
        .overlay(alignment: .trailing) {
            if canScrollRight {
                CarouselArrowButton(systemName: "chevron.compact.right") {
                    let maxOffset = max(0, geometry.contentWidth - geometry.containerWidth)
                    let target = min(maxOffset, geometry.offsetX + geometry.containerWidth * stepFraction)
                    scrollProxy.scroll(toX: target)
                }
                .padding(.trailing, 8)
                .offset(y: arrowVerticalOffset)
                .opacity(isHovering ? 1 : 0)
                .allowsHitTesting(isHovering)
            }
        }
        .onHover { hovering in
            withAnimation(.easeInOut(duration: 0.15)) {
                isHovering = hovering
            }
        }
    }

    private func refreshArrowState() {
        let newLeft = geometry.offsetX > 4
        let newRight = geometry.contentWidth - geometry.containerWidth - geometry.offsetX > 4
        if canScrollLeft != newLeft { canScrollLeft = newLeft }
        if canScrollRight != newRight { canScrollRight = newRight }
    }
}

private struct CarouselArrowButton: View {
    let systemName: String
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: systemName)
                .font(.system(size: 26, weight: .semibold))
                .foregroundStyle(.white)
                .frame(width: 30, height: 54)
                .background(Color.black.opacity(0.5), in: Capsule())
                .overlay(Capsule().stroke(Color.white.opacity(0.22), lineWidth: 0.6))
                .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .focusable(false)
    }
}
