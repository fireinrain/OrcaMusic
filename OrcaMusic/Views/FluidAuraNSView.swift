import SwiftUI
import AppKit
import QuartzCore

// MARK: - Shared AppKit Window Visibility & CoreAnimation Power-Saving Helpers

@MainActor
func setCALayer(_ layer: CALayer, animating shouldAnimate: Bool) {
    if shouldAnimate {
        if layer.speed == 0.0 {
            let pausedTime = layer.timeOffset
            layer.speed = 1.0
            layer.timeOffset = 0.0
            layer.beginTime = 0.0
            layer.beginTime = layer.convertTime(CACurrentMediaTime(), from: nil) - pausedTime
        }
    } else if layer.speed != 0.0 {
        let pausedTime = layer.convertTime(CACurrentMediaTime(), from: nil)
        layer.speed = 0.0
        layer.timeOffset = pausedTime
    }
}

@MainActor
final class NSViewWindowVisibilityObserver {
    private weak var view: NSView?
    private nonisolated(unsafe) var tokens: [NSObjectProtocol] = []
    private let onVisibilityChange: (Bool) -> Void
    private(set) var isVisible: Bool = true

    init(view: NSView, onVisibilityChange: @escaping (Bool) -> Void) {
        self.view = view
        self.onVisibilityChange = onVisibilityChange
    }

    func updateWindowObservers() {
        for token in tokens { NotificationCenter.default.removeObserver(token) }
        tokens.removeAll()

        guard let window = view?.window else {
            setVisible(false)
            return
        }

        let center = NotificationCenter.default
        let names: [Notification.Name] = [
            NSWindow.didChangeOcclusionStateNotification,
            NSWindow.didMiniaturizeNotification,
            NSWindow.didDeminiaturizeNotification,
            NSWindow.willCloseNotification
        ]
        for name in names {
            let isWillClose = (name == NSWindow.willCloseNotification)
            let token = center.addObserver(forName: name, object: window, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated {
                    guard let self else { return }
                    if isWillClose { self.setVisible(false) } else { self.refreshVisibility() }
                }
            }
            tokens.append(token)
        }
        refreshVisibility()
    }

    func refreshVisibility() {
        guard let window = view?.window else {
            setVisible(false)
            return
        }
        setVisible(window.isVisible && !window.isMiniaturized && window.occlusionState.contains(.visible))
    }

    private func setVisible(_ newValue: Bool) {
        guard isVisible != newValue else { return }
        isVisible = newValue
        onVisibilityChange(newValue)
    }

    deinit {
        for token in tokens { NotificationCenter.default.removeObserver(token) }
    }
}

// MARK: - CoreAnimation 硬件加速流光画布 (64x64 硬件双线性纹理，缩放零重绘，16x 低开销)

final class FluidAuraNSView: NSView {
    private static let sharedColorSpace = CGColorSpaceCreateDeviceRGB()
    private static let auraTextureSize = 64

    private let orbCount = 5
    private let baseGradientLayer = CAGradientLayer()
    private var orbLayers: [CALayer] = []
    private var currentSongId: Int = -1
    private var isPlaying: Bool = true
    private var isWindowVisible: Bool = false
    private var visibilityObserver: NSViewWindowVisibilityObserver?
    private var currentPalette: ArtworkColorPalette?
    private var hasAppliedPaletteTextures: Bool = false
    private var lastBounds: CGSize = .zero
    private var hasConfiguredLayout: Bool = false
    private var reduceMotionEnabled: Bool = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
    private nonisolated(unsafe) var reduceMotionObserver: NSObjectProtocol?

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        setupLayers()
        setupVisibilityObserver()
        setupReduceMotionObserver()
    }

    required init?(coder: NSCoder) {
        super.init(coder: coder)
        setupLayers()
        setupVisibilityObserver()
        setupReduceMotionObserver()
    }

    deinit {
        if let reduceMotionObserver {
            NotificationCenter.default.removeObserver(reduceMotionObserver)
        }
    }

    private func setupReduceMotionObserver() {
        reduceMotionObserver = NotificationCenter.default.addObserver(
            forName: NSWorkspace.accessibilityDisplayOptionsDidChangeNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self else { return }
                self.reduceMotionEnabled = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
                self.applyAnimationSpeed()
            }
        }
    }

    private func setupVisibilityObserver() {
        visibilityObserver = NSViewWindowVisibilityObserver(view: self) { [weak self] visible in
            guard let self else { return }
            self.isWindowVisible = visible
            self.applyAnimationSpeed()
        }
    }

    private func setupLayers() {
        wantsLayer = true
        let root = CALayer()
        root.masksToBounds = true
        root.backgroundColor = NSColor(srgbRed: 0.12, green: 0.14, blue: 0.22, alpha: 1.0).cgColor
        self.layer = root

        // 全屏柔和底层渐变，彻底避免四角透出死黑底色
        baseGradientLayer.type = .axial
        baseGradientLayer.startPoint = CGPoint(x: 0.0, y: 0.0)
        baseGradientLayer.endPoint = CGPoint(x: 1.0, y: 1.0)
        baseGradientLayer.locations = [0.0, 0.5, 1.0]
        root.addSublayer(baseGradientLayer)

        for _ in 0..<orbCount {
            let orb = CALayer()
            orb.minificationFilter = .linear
            orb.magnificationFilter = .linear
            root.addSublayer(orb)
            orbLayers.append(orb)
        }
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        visibilityObserver?.updateWindowObservers()
        guard window != nil else { return }
        needsLayout = true
    }

    override func setFrameSize(_ newSize: NSSize) {
        super.setFrameSize(newSize)
        needsLayout = true
    }

    override func layout() {
        super.layout()
        let width = bounds.width
        let height = bounds.height
        guard width > 20 && height > 20 else { return }
        layer?.frame = bounds
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        baseGradientLayer.frame = bounds
        CATransaction.commit()

        if !hasConfiguredLayout || abs(width - lastBounds.width) > 1 || abs(height - lastBounds.height) > 1 {
            lastBounds = bounds.size
            hasConfiguredLayout = true
            applyLayoutAndAnimations()
        }
    }

    func update(palette: ArtworkColorPalette, songId: Int, isPlaying: Bool) {
        let songChanged = (songId != currentSongId)
        currentSongId = songId

        if !hasAppliedPaletteTextures || songChanged || currentPalette != palette {
            applyColors(from: palette, animated: songChanged && hasAppliedPaletteTextures)
        }

        self.isPlaying = isPlaying
        applyAnimationSpeed()
    }

    private func applyLayoutAndAnimations() {
        let width = bounds.width
        let height = bounds.height
        guard width > 20 && height > 20 else { return }

        let orbDiameter = max(width, height) * 0.95
        let shimmerDiameter = max(width, height) * 0.70
        let orbBounds = CGRect(x: 0, y: 0, width: orbDiameter, height: orbDiameter)
        let shimmerBounds = CGRect(x: 0, y: 0, width: shimmerDiameter, height: shimmerDiameter)

        // 四象限舒展分布 + 扩大光斑半径，柔和覆盖画面四角而不出现暗角
        let specs: [(cx: CGFloat, cy: CGFloat, ax: CGFloat, ay: CGFloat, fx: CGFloat, fy: CGFloat, dur: CFTimeInterval)] = [
            (0.22, 0.24, 0.16, 0.14, 1.0, 2.0, 18.5),
            (0.78, 0.26, 0.16, 0.14, 1.0, 1.0, 21.2),
            (0.24, 0.76, 0.16, 0.14, 2.0, 1.0, 16.0),
            (0.76, 0.74, 0.15, 0.14, 1.0, 2.0, 24.0),
            (0.50, 0.48, 0.20, 0.14, 1.0, 2.0, 15.0)
        ]

        CATransaction.begin()
        CATransaction.setDisableActions(true)
        baseGradientLayer.frame = bounds
        for (idx, orb) in orbLayers.enumerated() where idx < specs.count {
            let s = specs[idx]
            orb.bounds = (idx == 4) ? shimmerBounds : orbBounds
            orb.position = CGPoint(x: width * s.cx, y: height * s.cy)
            orb.opacity = (idx == 4) ? 0.16 : 0.52
            orb.removeAllAnimations()

            let posAnim = CAKeyframeAnimation(keyPath: "position")
            posAnim.path = makeLissajousPath(
                width: width, height: height,
                centerX: s.cx, centerY: s.cy,
                ampX: s.ax, ampY: s.ay,
                freqX: s.fx, freqY: s.fy
            )
            posAnim.duration = s.dur
            posAnim.repeatCount = .infinity
            posAnim.calculationMode = .paced
            posAnim.isRemovedOnCompletion = false
            orb.add(posAnim, forKey: "fluidPosition")
        }
        CATransaction.commit()

        // 仅在尚未应用纹理时补绘，缩放窗口绝不重新生成 5 张光斑纹理
        if !hasAppliedPaletteTextures, let palette = currentPalette {
            applyColors(from: palette, animated: false)
        }
        applyAnimationSpeed()
    }

    private func applyColors(from palette: ArtworkColorPalette, animated: Bool) {
        currentPalette = palette
        hasAppliedPaletteTextures = true
        guard orbLayers.count >= 5 else { return }

        let colors = palette.colors
        let shimmerMid = palette.accent.blended(withFraction: 0.60, of: .white) ?? .white

        CATransaction.begin()
        if animated {
            CATransaction.setAnimationDuration(1.2)
            CATransaction.setAnimationTimingFunction(CAMediaTimingFunction(name: .easeInEaseOut))
        } else {
            CATransaction.setDisableActions(true)
        }

        let baseTint0 = (palette.primary.blended(withFraction: 0.42, of: palette.baseBackground) ?? palette.primary).cgColor
        let baseTint1 = (palette.secondary.blended(withFraction: 0.45, of: palette.baseBackground) ?? palette.secondary).cgColor
        let baseTint2 = (palette.ambient.blended(withFraction: 0.42, of: palette.baseBackground) ?? palette.ambient).cgColor
        layer?.backgroundColor = baseTint1
        baseGradientLayer.colors = [baseTint0, baseTint1, baseTint2]
        for idx in 0..<4 {
            let clr = colors[idx]
            orbLayers[idx].contents = makeRadialGradientImage(
                colors: [
                    clr.withAlphaComponent(0.92).cgColor,
                    clr.withAlphaComponent(0.72).cgColor,
                    clr.withAlphaComponent(0.42).cgColor,
                    clr.withAlphaComponent(0.16).cgColor,
                    clr.withAlphaComponent(0.0).cgColor
                ],
                locations: [0.0, 0.30, 0.60, 0.85, 1.0]
            )
        }
        orbLayers[4].contents = makeRadialGradientImage(
            colors: [
                NSColor.white.withAlphaComponent(0.65).cgColor,
                shimmerMid.withAlphaComponent(0.40).cgColor,
                shimmerMid.withAlphaComponent(0.18).cgColor,
                shimmerMid.withAlphaComponent(0.04).cgColor,
                NSColor.clear.cgColor
            ],
            locations: [0.0, 0.28, 0.55, 0.80, 1.0]
        )
        CATransaction.commit()
    }

    private func makeRadialGradientImage(colors: [CGColor], locations: [CGFloat]) -> CGImage? {
        let size = Self.auraTextureSize
        guard let ctx = CGContext(
            data: nil,
            width: size,
            height: size,
            bitsPerComponent: 8,
            bytesPerRow: size * 4,
            space: Self.sharedColorSpace,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ),
        let gradient = CGGradient(
            colorsSpace: Self.sharedColorSpace,
            colors: colors as CFArray,
            locations: locations
        ) else { return nil }

        let half = CGFloat(size) * 0.5
        let center = CGPoint(x: half, y: half)
        ctx.drawRadialGradient(gradient, startCenter: center, startRadius: 0, endCenter: center, endRadius: half, options: .drawsAfterEndLocation)
        return ctx.makeImage()
    }

    private func applyAnimationSpeed() {
        guard let rootLayer = self.layer else { return }
        let shouldAnimate = isPlaying && isWindowVisible && window != nil && !reduceMotionEnabled
        setCALayer(rootLayer, animating: shouldAnimate)
    }

    private func makeLissajousPath(
        width: CGFloat, height: CGFloat,
        centerX: CGFloat, centerY: CGFloat,
        ampX: CGFloat, ampY: CGFloat,
        freqX: CGFloat, freqY: CGFloat,
        steps: Int = 48
    ) -> CGPath {
        let path = CGMutablePath()
        for stepIndex in 0...steps {
            let theta = (CGFloat(stepIndex) / CGFloat(steps)) * 2.0 * .pi
            let pt = CGPoint(
                x: (centerX + ampX * sin(theta * freqX)) * width,
                y: (centerY + ampY * cos(theta * freqY)) * height
            )
            if stepIndex == 0 { path.move(to: pt) } else { path.addLine(to: pt) }
        }
        path.closeSubpath()
        return path
    }
}
