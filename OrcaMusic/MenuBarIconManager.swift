//
//  MenuBarIconManager.swift
//  OrcaMusic
//
//  Created by go love on 11/13/26.
//

import AppKit
import SwiftUI

/// 状态栏动效图标管理器：GPU 硬件图层三频声学律动 + 懒挂载 Popover（关闭时零 SwiftUI 重绘）
@MainActor
final class MenuBarIconManager: NSObject {
    static let shared = MenuBarIconManager()

    var isAnimationEnabled: Bool = UserDefaults.standard.object(forKey: "menubar_animation_enabled") == nil
        ? true
        : UserDefaults.standard.bool(forKey: "menubar_animation_enabled") {
        didSet {
            UserDefaults.standard.set(isAnimationEnabled, forKey: "menubar_animation_enabled")
            if !isAnimationEnabled {
                stopAnimation(immediate: true)
            } else if lastPlaybackState {
                startAnimation()
            }
        }
    }

    private var animationTimer: Timer?
    private var lastPlaybackState: Bool = false
    private var isDisplayAwake: Bool = true
    private nonisolated(unsafe) var workspaceObservers: [NSObjectProtocol] = []

    private var sinkProgress: CGFloat = 0.0
    private var targetSink: CGFloat = 0.0
    private var lastAppliedOffsets: (CGFloat, CGFloat, CGFloat) = (.nan, .nan, .nan)

    // MARK: - CoreAnimation Hardware Layers

    private var isAttached: Bool = false
    private weak var statusBarButton: NSButton?
    private var containerLayer: CALayer?
    private let note1Layer = CALayer()
    private let note2Layer = CALayer()
    private let note3Layer = CALayer()

    // MARK: - Native AppKit Status Item & Lazy Popover Hosting

    var statusItem: NSStatusItem?
    var popover: NSPopover?
    var eventMonitor: Any?
    var popoverRootViewFactory: (() -> AnyView)?

    private override init() {
        let base = Self.loadBaseIcon()
        super.init()
        setupLayers(from: base)
        setupWorkspaceObservers()
    }

    deinit {
        let center = NSWorkspace.shared.notificationCenter
        for token in workspaceObservers { center.removeObserver(token) }
    }

    private func setupWorkspaceObservers() {
        let center = NSWorkspace.shared.notificationCenter
        for name in [NSWorkspace.screensDidSleepNotification, NSWorkspace.sessionDidResignActiveNotification] {
            workspaceObservers.append(center.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated {
                    guard let self else { return }
                    self.isDisplayAwake = false
                    self.stopAnimation(immediate: true)
                }
            })
        }
        for name in [NSWorkspace.screensDidWakeNotification, NSWorkspace.sessionDidBecomeActiveNotification] {
            workspaceObservers.append(center.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated {
                    guard let self else { return }
                    self.isDisplayAwake = true
                    if self.lastPlaybackState && self.isAnimationEnabled {
                        self.targetSink = 1.0
                        self.startAnimation()
                    }
                }
            })
        }
    }

    func setup(playerManager: PlayerManager, themeManager: ThemeManager, languageManager: LanguageManager) {
        guard statusItem == nil else { return }

        let item = NSStatusBar.system.statusItem(withLength: 28)
        self.statusItem = item
        if let button = item.button {
            button.target = self
            button.action = #selector(handleStatusBarClick(_:))
            button.sendAction(on: [.leftMouseUp, .rightMouseUp])
            attach(to: button)
        }

        // 仅记录视图工厂，在 Popover 真正打开时才挂载 NSHostingController，关闭后释放，杜绝后台 4Hz/1Hz 空转重绘
        self.popoverRootViewFactory = {
            AnyView(
                MenuBarView()
                    .environment(playerManager)
                    .environment(themeManager)
                    .environment(languageManager)
            )
        }

        let pop = NSPopover()
        pop.behavior = .transient
        pop.animates = true
        pop.delegate = self
        self.popover = pop

        updatePlaybackState(isPlaying: playerManager.isPlaying)
    }

    func attachToStatusBarIfNeeded() {
        guard !isAttached, let button = statusItem?.button else { return }
        attach(to: button)
    }

    // MARK: - Hardware Layer Setup

    private func setupLayers(from base: NSImage) {
        guard let baseCgImage = base.cgImage(forProposedRect: nil, context: nil, hints: nil) else { return }
        let imageHeight = CGFloat(baseCgImage.height)
        let baseScale = CGFloat(baseCgImage.width) / 18.0
        let scale = NSScreen.main?.backingScaleFactor ?? 2.0

        let slices: [(CALayer, CGFloat, CGFloat)] = [
            (note1Layer, 0.0, 6.0),
            (note2Layer, 6.0, 5.5),
            (note3Layer, 11.5, 6.5)
        ]

        let container = CALayer()
        container.frame = CGRect(x: 0, y: 0, width: 18, height: 18)
        container.masksToBounds = true
        for (layer, x, width) in slices {
            layer.contents = baseCgImage.cropping(to: CGRect(x: x * baseScale, y: 0, width: width * baseScale, height: imageHeight))
            layer.contentsScale = scale
            layer.frame = CGRect(x: x, y: 0, width: width, height: 18.0)
            container.addSublayer(layer)
        }
        self.containerLayer = container
    }

    private func attach(to button: NSButton) {
        guard !isAttached, let container = containerLayer else { return }
        self.statusBarButton = button
        button.wantsLayer = true
        guard let parentLayer = button.layer else { return }
        button.image = nil
        container.frame = CGRect(
            x: max(0, round((button.bounds.width - 18.0) / 2.0)),
            y: max(0, round((button.bounds.height - 18.0) / 2.0)),
            width: 18, height: 18
        )
        parentLayer.addSublayer(container)
        isAttached = true
    }

    // MARK: - Playback Control & Animation Loop

    func updatePlaybackState(isPlaying: Bool) {
        lastPlaybackState = isPlaying
        attachToStatusBarIfNeeded()

        guard isAnimationEnabled else {
            stopAnimation(immediate: true)
            return
        }

        if isPlaying {
            targetSink = 1.0
            startAnimation()
        } else {
            targetSink = 0.0
            if animationTimer == nil {
                sinkProgress = 0.0
                applyOffsets(0, 0, 0)
            }
        }
    }

    private func startAnimation() {
        guard animationTimer == nil, isAnimationEnabled, isDisplayAwake else { return }
        AudioSpectrumManager.shared.tapBuffer.setEnabled(true)

        let timer = Timer(timeInterval: 0.033, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.handleAnimationFrame() }
        }
        timer.tolerance = 0.008
        animationTimer = timer
        RunLoop.main.add(timer, forMode: .common)
    }

    private func handleAnimationFrame() {
        guard isAnimationEnabled, isDisplayAwake else {
            stopAnimation(immediate: true)
            return
        }

        AudioSpectrumManager.shared.performSpectrumAnalysis()

        let sinkSpeed: CGFloat = lastPlaybackState ? 0.08 : 0.14
        sinkProgress += (targetSink - sinkProgress) * sinkSpeed

        if !lastPlaybackState && sinkProgress < 0.02 {
            sinkProgress = 0.0
            applyOffsets(0, 0, 0)
            stopAnimationTimer()
            AudioSpectrumManager.shared.reset()
            return
        }

        let floor1: CGFloat = 3.0 * sinkProgress
        let floor2: CGFloat = 5.0 * sinkProgress
        let floor3: CGFloat = 3.0 * sinkProgress

        let offsetY1: CGFloat
        let offsetY2: CGFloat
        let offsetY3: CGFloat
        if AudioSpectrumManager.shared.isAudioActive {
            let levels = AudioSpectrumManager.shared.currentLevels
            offsetY1 = floor1 - (levels.bass > 0.05 ? 5.5 * levels.bass * sinkProgress : 0)
            offsetY2 = floor2 - (levels.mid > 0.05 ? 6.5 * levels.mid * sinkProgress : 0)
            offsetY3 = floor3 - (levels.treble > 0.05 ? 5.0 * levels.treble * sinkProgress : 0)
        } else {
            offsetY1 = floor1
            offsetY2 = floor2
            offsetY3 = floor3
        }

        applyOffsets(offsetY1, offsetY2, offsetY3)
    }

    private func applyOffsets(_ offsetY1: CGFloat, _ offsetY2: CGFloat, _ offsetY3: CGFloat) {
        if abs(offsetY1 - lastAppliedOffsets.0) < 0.08,
           abs(offsetY2 - lastAppliedOffsets.1) < 0.08,
           abs(offsetY3 - lastAppliedOffsets.2) < 0.08 {
            return
        }
        lastAppliedOffsets = (offsetY1, offsetY2, offsetY3)

        if let btn = statusBarButton, let container = containerLayer {
            let origin = CGPoint(
                x: max(0, round((btn.bounds.width - 18.0) / 2.0)),
                y: max(0, round((btn.bounds.height - 18.0) / 2.0))
            )
            if container.frame.origin != origin { container.frame.origin = origin }
        }

        CATransaction.begin()
        CATransaction.setDisableActions(true)
        note1Layer.frame.origin.y = offsetY1
        note2Layer.frame.origin.y = offsetY2
        note3Layer.frame.origin.y = offsetY3
        CATransaction.commit()
    }

    private func stopAnimationTimer() {
        animationTimer?.invalidate()
        animationTimer = nil
    }

    private func stopAnimation(immediate: Bool = false) {
        if immediate {
            stopAnimationTimer()
            targetSink = 0.0
            sinkProgress = 0.0
            applyOffsets(0, 0, 0)
            AudioSpectrumManager.shared.tapBuffer.setEnabled(false)
            AudioSpectrumManager.shared.reset()
        } else {
            targetSink = 0.0
            if animationTimer == nil { applyOffsets(0, 0, 0) }
        }
    }

    private static func loadBaseIcon() -> NSImage {
        let source = NSImage(named: "MenuBarIcon") ?? NSApplication.shared.applicationIconImage
        guard let source else { return NSImage(size: NSSize(width: 18, height: 18)) }
        let icon = (source.copy() as? NSImage) ?? source
        icon.size = NSSize(width: 18, height: 18)
        icon.isTemplate = false
        return icon
    }
}
