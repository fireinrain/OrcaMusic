import SwiftUI
import AppKit

// MARK: - FMVinylRecordView (硬件加速黑胶唱片，纯 GPU 渲染，0% CPU 占用)

struct FMVinylRecordView: View {
    let song: APISong
    @Environment(PlayerManager.self) private var player
    @State private var coverImage: NSImage?
    @State private var loadTask: Task<Void, Never>?
    @State private var isHovering = false

    var body: some View {
        Button {
            withAnimation(.easeInOut(duration: 0.25)) {
                player.isShowingLyrics = true
            }
        } label: {
            ZStack {
                // 静态黑胶底层与大弥散投影 (完全独立静态，绝不旋转，WindowServer 零重绘)
                Circle()
                    .fill(Color(white: 0.10))
                    .frame(width: 260, height: 260)
                    .shadow(
                        color: .black.opacity(isHovering ? 0.48 : 0.38),
                        radius: isHovering ? 28 : 24,
                        y: isHovering ? 14 : 12
                    )

                // 旋转黑胶盘面 (全屏歌词遮挡时自动停转，零后台 GPU 合成)
                VinylDiscRepresentable(
                    image: coverImage,
                    isPlaying: player.isPlaying && !player.isShowingLyrics,
                    size: 260
                )
                    .frame(width: 260, height: 260)
                    .allowsHitTesting(false)

                // 鼠标悬停时的半透明优雅提示遮罩
                if isHovering {
                    Circle()
                        .fill(Color.black.opacity(0.32))
                        .frame(width: 260, height: 260)
                        .overlay {
                            VStack(spacing: 8) {
                                Image(systemName: "arrow.down.left.and.arrow.up.right")
                                    .font(.system(size: 26, weight: .semibold))
                                    .foregroundStyle(.white)
                                    .shadow(color: .black.opacity(0.5), radius: 4)

                                Text("查看歌词".localized)
                                    .font(.system(size: 13, weight: .medium))
                                    .foregroundStyle(.white)
                                    .shadow(color: .black.opacity(0.5), radius: 3)
                            }
                        }
                        .transition(.opacity)
                }
            }
            .contentShape(Circle())
            .scaleEffect(isHovering ? 1.025 : 1.0)
            .animation(.spring(response: 0.25, dampingFraction: 0.7), value: isHovering)
        }
        .buttonStyle(.plain)
        .onHover { hov in
            guard isHovering != hov else { return }
            isHovering = hov
            if hov {
                NSCursor.pointingHand.push()
            } else {
                NSCursor.pop()
            }
        }
        .help("点击封面查看歌词".localized)
        .onAppear {
            loadCover()
        }
        .onChange(of: song.id) { _, _ in
            loadCover()
        }
        .onDisappear {
            resetCursor()
            loadTask?.cancel()
            loadTask = nil
        }
    }

    private func resetCursor() {
        if isHovering {
            NSCursor.pop()
            isHovering = false
        }
    }

    private func loadCover() {
        loadTask?.cancel()
        let songId = song.id
        let coverUrl = song.coverUrl
        loadTask = Task { @MainActor in
            if let local = DownloadManager.shared.localCoverURL(for: songId) {
                let img = await Task.detached(priority: .userInitiated) { () -> NSImage? in
                    guard let cgThumb = downsample(url: local, maxPixelSize: 280) else { return nil }
                    return NSImage(cgImage: cgThumb, size: CGSize(width: 140, height: 140))
                }.value
                guard !Task.isCancelled, let finalImage = img else { return }
                self.coverImage = finalImage
                return
            }
            if let remote = coverUrl, !remote.isEmpty {
                let img = await ImagePipelineManager.shared.loadImage(for: remote, targetSize: 140)
                guard !Task.isCancelled, let finalImage = img else { return }
                self.coverImage = finalImage
            }
        }
    }
}

// MARK: - VinylDiscRepresentable (AppKit CoreAnimation 硬件加速层，0% CPU 损耗)

fileprivate struct VinylDiscRepresentable: NSViewRepresentable {
    let image: NSImage?
    let isPlaying: Bool
    let size: CGFloat

    func makeNSView(context: Context) -> VinylDiscNSView {
        let view = VinylDiscNSView(size: size)
        view.update(image: image, isPlaying: isPlaying)
        return view
    }

    func updateNSView(_ nsView: VinylDiscNSView, context: Context) {
        nsView.update(image: image, isPlaying: isPlaying)
    }
}

private final class VinylDiscNSView: NSView {
    private let rotatingLayer = CALayer()
    private let groovesLayer = CAShapeLayer()
    private let artworkLayer = CALayer()
    private let spindleLayer = CALayer()
    private var isSpinning = false
    private var desiredPlaying = false
    private var isWindowVisible = false
    private var lastImageID: ObjectIdentifier?
    private var visibilityObserver: NSViewWindowVisibilityObserver?
    private let discSize: CGFloat

    init(size: CGFloat) {
        self.discSize = size
        super.init(frame: NSRect(x: 0, y: 0, width: size, height: size))
        wantsLayer = true
        setupLayers()
        visibilityObserver = NSViewWindowVisibilityObserver(view: self) { [weak self] visible in
            guard let self else { return }
            self.isWindowVisible = visible
            self.refreshSpinState()
        }
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        visibilityObserver?.updateWindowObservers()
    }

    private func setupLayers() {
        guard let rootLayer = self.layer else { return }
        rootLayer.masksToBounds = false

        let scale = NSScreen.main?.backingScaleFactor ?? 2.0

        // 旋转层：中心对齐，基于中心锚点旋转
        rotatingLayer.frame = CGRect(x: 0, y: 0, width: discSize, height: discSize)
        rotatingLayer.position = CGPoint(x: discSize / 2, y: discSize / 2)
        rotatingLayer.anchorPoint = CGPoint(x: 0.5, y: 0.5)
        rotatingLayer.contentsScale = scale

        // 1. 黑胶盘面背景
        let discBase = CALayer()
        discBase.frame = rotatingLayer.bounds
        discBase.backgroundColor = NSColor(white: 0.11, alpha: 1.0).cgColor
        discBase.cornerRadius = discSize / 2
        discBase.masksToBounds = true
        discBase.borderColor = NSColor(white: 1.0, alpha: 0.12).cgColor
        discBase.borderWidth = 1
        discBase.contentsScale = scale
        rotatingLayer.addSublayer(discBase)

        // 2. 唱片微反光音轨纹理 (Grooves)
        let path = CGMutablePath()
        path.addEllipse(in: CGRect(x: 25, y: 25, width: discSize - 50, height: discSize - 50))
        path.addEllipse(in: CGRect(x: 45, y: 45, width: discSize - 90, height: discSize - 90))
        groovesLayer.path = path
        groovesLayer.fillColor = nil
        groovesLayer.strokeColor = NSColor(white: 1.0, alpha: 0.045).cgColor
        groovesLayer.lineWidth = 14
        groovesLayer.contentsScale = scale
        rotatingLayer.addSublayer(groovesLayer)

        // 3. 唱片中心封面图片
        let artworkSize: CGFloat = discSize * 0.54
        let artworkOrigin = (discSize - artworkSize) / 2
        artworkLayer.frame = CGRect(x: artworkOrigin, y: artworkOrigin, width: artworkSize, height: artworkSize)
        artworkLayer.cornerRadius = artworkSize / 2
        artworkLayer.masksToBounds = true
        artworkLayer.contentsGravity = .resizeAspectFill
        artworkLayer.borderColor = NSColor(white: 0.0, alpha: 0.45).cgColor
        artworkLayer.borderWidth = 2
        artworkLayer.backgroundColor = NSColor(white: 0.18, alpha: 1.0).cgColor
        artworkLayer.contentsScale = scale
        rotatingLayer.addSublayer(artworkLayer)

        // 4. 中心小转轴孔
        let spindleSize: CGFloat = 24
        let spindleOrigin = (discSize - spindleSize) / 2
        spindleLayer.frame = CGRect(x: spindleOrigin, y: spindleOrigin, width: spindleSize, height: spindleSize)
        spindleLayer.backgroundColor = NSColor(white: 0.08, alpha: 1.0).cgColor
        spindleLayer.cornerRadius = spindleSize / 2
        spindleLayer.borderColor = NSColor(white: 1.0, alpha: 0.22).cgColor
        spindleLayer.borderWidth = 1
        spindleLayer.contentsScale = scale
        rotatingLayer.addSublayer(spindleLayer)

        rootLayer.addSublayer(rotatingLayer)

        // 注册无限平滑旋转动画
        let rotation = CABasicAnimation(keyPath: "transform.rotation.z")
        rotation.fromValue = 0
        rotation.toValue = CGFloat.pi * 2
        rotation.duration = 25
        rotation.repeatCount = .infinity
        rotation.isRemovedOnCompletion = false
        rotatingLayer.add(rotation, forKey: "vinylSpin")

        // 初始速度设为 0 (暂停状态)
        rotatingLayer.speed = 0.0
    }

    func update(image: NSImage?, isPlaying: Bool) {
        let newID = image.map(ObjectIdentifier.init)
        if newID != lastImageID {
            lastImageID = newID
            if let img = image {
                artworkLayer.contents = img.cgImage(forProposedRect: nil, context: nil, hints: nil) ?? img
            } else {
                artworkLayer.contents = nil
            }
        }

        desiredPlaying = isPlaying
        refreshSpinState()
    }

    private func refreshSpinState() {
        let shouldSpin = desiredPlaying && isWindowVisible && window != nil
        guard shouldSpin != isSpinning else { return }
        setCALayer(rotatingLayer, animating: shouldSpin)
        isSpinning = shouldSpin
    }
}
