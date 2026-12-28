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

private struct CarouselContentFramePreferenceKey: PreferenceKey {
    static var defaultValue: CGRect = .zero
    static func reduce(value: inout CGRect, nextValue: () -> CGRect) {
        value = nextValue()
    }
}

private struct CarouselContainerWidthPreferenceKey: PreferenceKey {
    static var defaultValue: CGFloat = 0
    static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) {
        value = max(value, nextValue())
    }
}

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

private struct LegacyScrollViewAccessor: NSViewRepresentable {
    let onResolve: (NSScrollView) -> Void

    func makeNSView(context: Context) -> Viewer {
        let view = Viewer()
        view.onResolve = onResolve
        return view
    }

    func updateNSView(_ nsView: Viewer, context: Context) {
        nsView.onResolve = onResolve
        nsView.resolve()
    }

    final class Viewer: NSView {
        var onResolve: ((NSScrollView) -> Void)?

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
                self.onResolve?(scrollView)
            }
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
                    GeometryReader { proxy in
                        Color.clear.preference(
                            key: CarouselContentFramePreferenceKey.self,
                            value: proxy.frame(in: .named("horizontalCarousel"))
                        )
                    }
                )
                .background(
                    LegacyScrollViewAccessor { scrollView in
                        scrollProxy.scrollView = scrollView
                    }
                )
        }
        .frame(height: contentHeight > 0 ? contentHeight : nil)
        .background(
            GeometryReader { outer in
                Color.clear.preference(
                    key: CarouselContainerWidthPreferenceKey.self,
                    value: outer.size.width
                )
            }
        )
        .coordinateSpace(name: "horizontalCarousel")
        .onPreferenceChange(CarouselContentFramePreferenceKey.self) { frame in
            geometry.offsetX = max(0, -frame.minX)
            geometry.contentWidth = frame.width
            if frame.height > 0, abs(contentHeight - frame.height) > 0.5 {
                contentHeight = frame.height
            }
            refreshArrowState()
        }
        .onPreferenceChange(CarouselContainerWidthPreferenceKey.self) { width in
            geometry.containerWidth = width
            refreshArrowState()
        }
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
