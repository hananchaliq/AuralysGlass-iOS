import Metal
import MetalKit
import SwiftUI
import UIKit

/// Strictly 16-byte aligned (7 x SIMD4<Float> = 112 bytes) shared uniform block
/// matching `struct LiquidDockUniforms` in `LiquidGlassCompositor.metal` 1:1.
struct LiquidDockUniforms {
    var stripAndBlur: SIMD4<Float>
    var navRect: SIMD4<Float>
    var miniRect: SIMD4<Float>
    var loupeGeom: SIMD4<Float>
    var opticsA: SIMD4<Float>
    var opticsB: SIMD4<Float>
    var touchRipple: SIMD4<Float>
}

/// Non-observable weak-reference bridge connecting the isolated Backdrop & Foreground
/// UIHostingController subtrees to the Metal Live Backdrop Compositor with zero SwiftUI redraw loops.
@MainActor
final class BackdropCaptureBridge {
    weak var backdropView: UIView?
    weak var foregroundView: UIView?
    var miniSwipeOffsetX: CGFloat = 0
    var isPlayerExpanded: Bool = false
}

enum CaptureHostRole {
    case backdrop
    case foreground
}

/// Hosts a SwiftUI subtree inside a dedicated UIViewController so `CALayer.render(in:)`
/// captures ONLY that exact subtree (zero recursion with sibling `MTKView`!).
struct IsolatedCaptureHostView<Content: View>: UIViewControllerRepresentable {
    let bridge: BackdropCaptureBridge
    let role: CaptureHostRole
    let content: Content

    init(bridge: BackdropCaptureBridge, role: CaptureHostRole, @ViewBuilder content: () -> Content) {
        self.bridge = bridge
        self.role = role
        self.content = content()
    }

    func makeUIViewController(context: Context) -> IsolatedCaptureHostController<Content> {
        IsolatedCaptureHostController(rootView: content, bridge: bridge, role: role)
    }

    func updateUIViewController(_ uiViewController: IsolatedCaptureHostController<Content>, context: Context) {
        uiViewController.update(rootView: content, bridge: bridge, role: role)
    }
}

final class IsolatedCaptureHostController<Content: View>: UIViewController {
    private let hostingController: UIHostingController<Content>
    private weak var bridge: BackdropCaptureBridge?
    private var role: CaptureHostRole

    init(rootView: Content, bridge: BackdropCaptureBridge, role: CaptureHostRole) {
        self.hostingController = UIHostingController(rootView: rootView)
        self.bridge = bridge
        self.role = role
        super.init(nibName: nil, bundle: nil)
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func viewDidLoad() {
        super.viewDidLoad()

        overrideUserInterfaceStyle = .dark
        view.backgroundColor = .clear
        view.isOpaque = false
        hostingController.view.backgroundColor = .clear
        hostingController.view.isOpaque = false

        if role == .foreground {
            view.isUserInteractionEnabled = false
            hostingController.view.isUserInteractionEnabled = false
            hostingController.safeAreaRegions = []
        }

        addChild(hostingController)
        hostingController.view.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(hostingController.view)
        NSLayoutConstraint.activate([
            hostingController.view.topAnchor.constraint(equalTo: view.topAnchor),
            hostingController.view.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            hostingController.view.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            hostingController.view.bottomAnchor.constraint(equalTo: view.bottomAnchor)
        ])
        hostingController.didMove(toParent: self)
        registerInBridge()
    }

    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        registerInBridge()
    }

    func update(rootView: Content, bridge: BackdropCaptureBridge, role: CaptureHostRole) {
        self.bridge = bridge
        self.role = role
        hostingController.rootView = rootView
        registerInBridge()
    }

    private func registerInBridge() {
        guard isViewLoaded else { return }
        switch role {
        case .backdrop:
            bridge?.backdropView = view
        case .foreground:
            bridge?.foregroundView = view
        }
    }
}

/// Non-MainActor resource holder so `deinit` cleanly releases CGContext -> raw pixel buffers
/// and removes NotificationCenter observers without Swift 6 actor-isolation violations.
private final class DockCaptureResourceStore {
    var backdropContext: CGContext?
    var backdropPixelBuffer: UnsafeMutableRawPointer?
    var backdropBytesPerRow: Int = 0
    var backdropTexSize: (w: Int, h: Int) = (0, 0)

    var foregroundContext: CGContext?
    var foregroundPixelBuffer: UnsafeMutableRawPointer?
    var foregroundBytesPerRow: Int = 0
    var foregroundTexSize: (w: Int, h: Int) = (0, 0)

    var lifecycleObservers: [NSObjectProtocol] = []

    func releasePixelBuffers() {
        backdropContext = nil
        backdropPixelBuffer?.deallocate()
        backdropPixelBuffer = nil
        backdropBytesPerRow = 0
        backdropTexSize = (0, 0)

        foregroundContext = nil
        foregroundPixelBuffer?.deallocate()
        foregroundPixelBuffer = nil
        foregroundBytesPerRow = 0
        foregroundTexSize = (0, 0)
    }

    deinit {
        for observer in lifecycleObservers {
            NotificationCenter.default.removeObserver(observer)
        }
        releasePixelBuffers()
    }
}

/// Real-time 2-Pass Metal Live Backdrop Compositor (`MTKView`):
/// - Triple-buffered zero-allocation BGRA8 `MTLTexture` ring (`DispatchSemaphore(value: 3)`) so CPU
///   `tex.replace(...)` NEVER races an in-flight 120Hz ProMotion GPU command buffer.
/// - Pass 1: 17-tap separable Gaussian blur (`barBlur = 7px` default).
/// - Pass 2: Curved-edge refraction + `saturation = 220%` + `tintOpacity = 38%` + `152deg` 1px rim
///   for both Mini-Player and Bottom Navbar, composited seamlessly with Layer 2 foreground.
/// - Pass 3: Crystal-clear overflowing `114x80` Snell's Law + RGB Chromatic Aberration loupe
///   refracting the entire composited scene (live colorful covers + glass bar + rim + all 4 icons!).
/// - Strictly background-GPU-safe for `UIBackgroundModes: audio` and auto-pauses when FullPlayerView is open.
struct MetalLiquidDockView: UIViewRepresentable {
    let bridge: BackdropCaptureBridge
    let physics: LiquidLoupePhysics
    let glassConfig: LiquidGlassConfig
    let hasMiniPlayer: Bool
    let safeAreaBottom: CGFloat
    let isPlayerExpanded: Bool

    func makeCoordinator() -> Coordinator {
        Coordinator(
            bridge: bridge,
            physics: physics,
            glassConfig: glassConfig,
            hasMiniPlayer: hasMiniPlayer,
            safeAreaBottom: safeAreaBottom
        )
    }

    func makeUIView(context: Context) -> MTKView {
        let view = MTKView()
        view.isOpaque = false
        view.backgroundColor = .clear
        view.layer.isOpaque = false
        view.isUserInteractionEnabled = false
        view.colorPixelFormat = .bgra8Unorm
        view.clearColor = MTLClearColor(red: 0, green: 0, blue: 0, alpha: 0)
        view.framebufferOnly = true
        view.enableSetNeedsDisplay = false
        view.preferredFramesPerSecond = 60

        if let device = MTLCreateSystemDefaultDevice() {
            view.device = device
            context.coordinator.attach(mtkView: view, device: device)
        } else {
            view.isPaused = true
        }
        return view
    }

    func updateUIView(_ uiView: MTKView, context: Context) {
        context.coordinator.updateState(
            hasMiniPlayer: hasMiniPlayer,
            safeAreaBottom: safeAreaBottom,
            isPlayerExpanded: isPlayerExpanded
        )
    }

    @MainActor
    final class Coordinator: NSObject, MTKViewDelegate {
        private static let maxInFlightFrames = 3

        private let bridge: BackdropCaptureBridge
        private let physics: LiquidLoupePhysics
        private let glassConfig: LiquidGlassConfig
        private var hasMiniPlayer: Bool
        private var safeAreaBottom: CGFloat
        private var isPlayerExpanded: Bool = false

        private weak var mtkView: MTKView?
        private var device: MTLDevice?
        private var commandQueue: MTLCommandQueue?
        private var blurPipeline: MTLRenderPipelineState?
        private var compositePipeline: MTLRenderPipelineState?
        private var presentPipeline: MTLRenderPipelineState?

        // Triple-buffered upload ring + in-flight semaphore (zero CPU/GPU data race at 120Hz!)
        private let inFlightSemaphore = DispatchSemaphore(value: Coordinator.maxInFlightFrames)
        private var frameSlotIndex: Int = 0
        private var allocatedStripSize: CGSize = .zero
        private var rawBackdropRing: [MTLTexture] = []
        private var foregroundRing: [MTLTexture] = []
        private var blurHTex: MTLTexture?
        private var blurVTex: MTLTexture?
        private var compositedTex: MTLTexture?

        private let resources = DockCaptureResourceStore()
        private var isAppInBackground: Bool
        private var isCapturing = false
        private var lastBackdropCaptureTime: CFTimeInterval = 0
        private var hasPopulatedInitialBackdrop = false

        init(
            bridge: BackdropCaptureBridge,
            physics: LiquidLoupePhysics,
            glassConfig: LiquidGlassConfig,
            hasMiniPlayer: Bool,
            safeAreaBottom: CGFloat
        ) {
            self.bridge = bridge
            self.physics = physics
            self.glassConfig = glassConfig
            self.hasMiniPlayer = hasMiniPlayer
            self.safeAreaBottom = safeAreaBottom
            self.isAppInBackground = (UIApplication.shared.applicationState == .background)
            super.init()
            installLifecycleObservers()
        }

        func attach(mtkView: MTKView, device: MTLDevice) {
            self.mtkView = mtkView
            self.device = device
            self.commandQueue = device.makeCommandQueue()
            buildPipelines(device: device, pixelFormat: mtkView.colorPixelFormat)
            mtkView.delegate = self
            updatePauseState()
        }

        func updateState(hasMiniPlayer: Bool, safeAreaBottom: CGFloat, isPlayerExpanded: Bool) {
            self.hasMiniPlayer = hasMiniPlayer
            self.safeAreaBottom = safeAreaBottom
            self.isPlayerExpanded = isPlayerExpanded
            bridge.isPlayerExpanded = isPlayerExpanded
            updatePauseState()
        }

        private func installLifecycleObservers() {
            let nc = NotificationCenter.default
            let bgObserver = nc.addObserver(
                forName: UIApplication.didEnterBackgroundNotification,
                object: nil,
                queue: .main
            ) { [weak self] _ in
                MainActor.assumeIsolated {
                    self?.isAppInBackground = true
                    self?.updatePauseState()
                }
            }
            let resignObserver = nc.addObserver(
                forName: UIApplication.willResignActiveNotification,
                object: nil,
                queue: .main
            ) { [weak self] _ in
                MainActor.assumeIsolated {
                    self?.isAppInBackground = true
                    self?.updatePauseState()
                }
            }
            let activeObserver = nc.addObserver(
                forName: UIApplication.didBecomeActiveNotification,
                object: nil,
                queue: .main
            ) { [weak self] _ in
                MainActor.assumeIsolated {
                    self?.isAppInBackground = false
                    self?.lastBackdropCaptureTime = 0
                    self?.updatePauseState()
                }
            }
            let fgObserver = nc.addObserver(
                forName: UIApplication.willEnterForegroundNotification,
                object: nil,
                queue: .main
            ) { [weak self] _ in
                MainActor.assumeIsolated {
                    self?.isAppInBackground = false
                    self?.lastBackdropCaptureTime = 0
                    self?.updatePauseState()
                }
            }
            resources.lifecycleObservers = [bgObserver, resignObserver, activeObserver, fgObserver]
        }

        private func updatePauseState() {
            guard let mtkView else { return }
            let ready = blurPipeline != nil && compositePipeline != nil && presentPipeline != nil
            let bgNow = isAppInBackground || UIApplication.shared.applicationState == .background
            let shouldPause = !ready || bgNow || isPlayerExpanded
            if mtkView.isPaused != shouldPause {
                mtkView.isPaused = shouldPause
            }
        }

        private func buildPipelines(device: MTLDevice, pixelFormat: MTLPixelFormat) {
            guard let library = device.makeDefaultLibrary(),
                  let vertexFn = library.makeFunction(name: "liquidDockVertex"),
                  let blurFn = library.makeFunction(name: "separableGaussianBlurFragment"),
                  let compFn = library.makeFunction(name: "dockBackdropAndCompositeFragment"),
                  let presentFn = library.makeFunction(name: "liquidLoupePresentFragment") else {
                return
            }

            do {
                let blurDesc = MTLRenderPipelineDescriptor()
                blurDesc.vertexFunction = vertexFn
                blurDesc.fragmentFunction = blurFn
                blurDesc.colorAttachments[0].pixelFormat = .bgra8Unorm
                self.blurPipeline = try device.makeRenderPipelineState(descriptor: blurDesc)

                let compDesc = MTLRenderPipelineDescriptor()
                compDesc.vertexFunction = vertexFn
                compDesc.fragmentFunction = compFn
                compDesc.colorAttachments[0].pixelFormat = .bgra8Unorm
                self.compositePipeline = try device.makeRenderPipelineState(descriptor: compDesc)

                let presentDesc = MTLRenderPipelineDescriptor()
                presentDesc.vertexFunction = vertexFn
                presentDesc.fragmentFunction = presentFn
                presentDesc.colorAttachments[0].pixelFormat = pixelFormat
                self.presentPipeline = try device.makeRenderPipelineState(descriptor: presentDesc)
            } catch {
                self.blurPipeline = nil
                self.compositePipeline = nil
                self.presentPipeline = nil
            }
        }

        private func ensureTextures(for stripSize: CGSize) -> Bool {
            guard let device, stripSize.width >= 40, stripSize.height >= 40 else { return false }
            if abs(stripSize.width - allocatedStripSize.width) < 0.5 &&
                abs(stripSize.height - allocatedStripSize.height) < 0.5 &&
                rawBackdropRing.count == Self.maxInFlightFrames &&
                foregroundRing.count == Self.maxInFlightFrames &&
                compositedTex != nil {
                return true
            }

            let bgScale: CGFloat = 1.5
            let fgScale: CGFloat = 2.0
            let bgW = max(32, Int((stripSize.width * bgScale).rounded()))
            let bgH = max(32, Int((stripSize.height * bgScale).rounded()))
            let fgW = max(32, Int((stripSize.width * fgScale).rounded()))
            let fgH = max(32, Int((stripSize.height * fgScale).rounded()))

            let bgUploadDesc = MTLTextureDescriptor.texture2DDescriptor(
                pixelFormat: .bgra8Unorm,
                width: bgW,
                height: bgH,
                mipmapped: false
            )
            bgUploadDesc.storageMode = .shared
            bgUploadDesc.usage = [.shaderRead]

            let bgRTDesc = MTLTextureDescriptor.texture2DDescriptor(
                pixelFormat: .bgra8Unorm,
                width: bgW,
                height: bgH,
                mipmapped: false
            )
            bgRTDesc.storageMode = .private
            bgRTDesc.usage = [.shaderRead, .renderTarget]

            let fgUploadDesc = MTLTextureDescriptor.texture2DDescriptor(
                pixelFormat: .bgra8Unorm,
                width: fgW,
                height: fgH,
                mipmapped: false
            )
            fgUploadDesc.storageMode = .shared
            fgUploadDesc.usage = [.shaderRead]

            let compRTDesc = MTLTextureDescriptor.texture2DDescriptor(
                pixelFormat: .bgra8Unorm,
                width: fgW,
                height: fgH,
                mipmapped: false
            )
            compRTDesc.storageMode = .private
            compRTDesc.usage = [.shaderRead, .renderTarget]

            var newBgRing: [MTLTexture] = []
            var newFgRing: [MTLTexture] = []
            for _ in 0..<Self.maxInFlightFrames {
                guard let bgTex = device.makeTexture(descriptor: bgUploadDesc),
                      let fgTex = device.makeTexture(descriptor: fgUploadDesc) else {
                    return false
                }
                newBgRing.append(bgTex)
                newFgRing.append(fgTex)
            }

            guard let hTex = device.makeTexture(descriptor: bgRTDesc),
                  let vTex = device.makeTexture(descriptor: bgRTDesc),
                  let compTex = device.makeTexture(descriptor: compRTDesc) else {
                return false
            }

            resources.releasePixelBuffers()

            let bgBPR = bgW * 4
            let bgMem = UnsafeMutableRawPointer.allocate(byteCount: bgBPR * bgH, alignment: 64)
            bgMem.initializeMemory(as: UInt8.self, repeating: 0, count: bgBPR * bgH)

            let fgBPR = fgW * 4
            let fgMem = UnsafeMutableRawPointer.allocate(byteCount: fgBPR * fgH, alignment: 64)
            fgMem.initializeMemory(as: UInt8.self, repeating: 0, count: fgBPR * fgH)

            let colorSpace = CGColorSpaceCreateDeviceRGB()
            let bitmapInfo = CGBitmapInfo.byteOrder32Little.rawValue | CGImageAlphaInfo.premultipliedFirst.rawValue

            guard let bgCtx = CGContext(
                data: bgMem,
                width: bgW,
                height: bgH,
                bitsPerComponent: 8,
                bytesPerRow: bgBPR,
                space: colorSpace,
                bitmapInfo: bitmapInfo
            ), let fgCtx = CGContext(
                data: fgMem,
                width: fgW,
                height: fgH,
                bitsPerComponent: 8,
                bytesPerRow: fgBPR,
                space: colorSpace,
                bitmapInfo: bitmapInfo
            ) else {
                bgMem.deallocate()
                fgMem.deallocate()
                return false
            }

            bgCtx.interpolationQuality = .medium
            fgCtx.interpolationQuality = .high

            self.rawBackdropRing = newBgRing
            self.foregroundRing = newFgRing
            self.blurHTex = hTex
            self.blurVTex = vTex
            self.compositedTex = compTex

            resources.backdropPixelBuffer = bgMem
            resources.backdropBytesPerRow = bgBPR
            resources.backdropContext = bgCtx
            resources.backdropTexSize = (bgW, bgH)

            resources.foregroundPixelBuffer = fgMem
            resources.foregroundBytesPerRow = fgBPR
            resources.foregroundContext = fgCtx
            resources.foregroundTexSize = (fgW, fgH)

            self.allocatedStripSize = stripSize
            self.lastBackdropCaptureTime = 0
            self.hasPopulatedInitialBackdrop = false
            return true
        }

        private func captureBackdropStrip(mtkView: MTKView, into tex: MTLTexture, reRenderCPU: Bool) {
            guard let backdropView = bridge.backdropView,
                  backdropView.window != nil,
                  let ctx = resources.backdropContext,
                  let mem = resources.backdropPixelBuffer else {
                return
            }

            let stripBounds = mtkView.bounds
            guard stripBounds.width > 10, stripBounds.height > 10 else { return }

            let texW = resources.backdropTexSize.w
            let texH = resources.backdropTexSize.h

            if reRenderCPU || !hasPopulatedInitialBackdrop {
                let stripInBackdrop = mtkView.convert(stripBounds, to: backdropView)
                let scaleX = CGFloat(texW) / stripBounds.width
                let scaleY = CGFloat(texH) / stripBounds.height

                ctx.saveGState()
                ctx.setFillColor(red: 5.0 / 255.0, green: 5.0 / 255.0, blue: 8.0 / 255.0, alpha: 1.0)
                ctx.fill(CGRect(x: 0, y: 0, width: texW, height: texH))
                ctx.translateBy(x: 0, y: CGFloat(texH))
                ctx.scaleBy(x: scaleX, y: -scaleY)
                ctx.translateBy(x: -stripInBackdrop.origin.x, y: -stripInBackdrop.origin.y)
                ctx.clip(to: stripInBackdrop)
                backdropView.layer.render(in: ctx)
                ctx.restoreGState()
                hasPopulatedInitialBackdrop = true
            }

            tex.replace(
                region: MTLRegionMake2D(0, 0, texW, texH),
                mipmapLevel: 0,
                withBytes: mem,
                bytesPerRow: resources.backdropBytesPerRow
            )
        }

        private func captureForegroundStrip(into tex: MTLTexture) {
            guard let fgView = bridge.foregroundView,
                  fgView.window != nil,
                  let ctx = resources.foregroundContext,
                  let mem = resources.foregroundPixelBuffer else {
                return
            }

            let bounds = fgView.bounds
            guard bounds.width > 10, bounds.height > 10 else { return }

            let texW = resources.foregroundTexSize.w
            let texH = resources.foregroundTexSize.h
            let scaleX = CGFloat(texW) / bounds.width
            let scaleY = CGFloat(texH) / bounds.height

            ctx.saveGState()
            ctx.clear(CGRect(x: 0, y: 0, width: texW, height: texH))
            ctx.translateBy(x: 0, y: CGFloat(texH))
            ctx.scaleBy(x: scaleX, y: -scaleY)
            // Prefer presentation layer so MarqueeText & SwiftUI springs animate smoothly inside foregroundTex
            if let presentation = fgView.layer.presentation() {
                presentation.render(in: ctx)
            } else {
                fgView.layer.render(in: ctx)
            }
            ctx.restoreGState()

            tex.replace(
                region: MTLRegionMake2D(0, 0, texW, texH),
                mipmapLevel: 0,
                withBytes: mem,
                bytesPerRow: resources.foregroundBytesPerRow
            )
        }

        func mtkView(_ view: MTKView, drawableSizeWillChange size: CGSize) {
            allocatedStripSize = .zero
        }

        func draw(in view: MTKView) {
            guard !isAppInBackground,
                  !isPlayerExpanded,
                  !isCapturing,
                  UIApplication.shared.applicationState != .background,
                  view.window != nil else {
                return
            }

            let targetFPS = physics.isAnimating ? 120 : 60
            if view.preferredFramesPerSecond != targetFPS {
                view.preferredFramesPerSecond = targetFPS
            }

            let stripSize = view.bounds.size
            guard ensureTextures(for: stripSize),
                  let commandQueue,
                  let blurPipeline,
                  let compositePipeline,
                  let presentPipeline,
                  let blurHTex,
                  let blurVTex,
                  let compositedTex,
                  let drawable = view.currentDrawable,
                  let presentPassDesc = view.currentRenderPassDescriptor else {
                return
            }

            // Non-blocking ring acquisition so heavy background GPU work (Vision / MP4 export) never stalls main thread
            guard inFlightSemaphore.wait(timeout: .now()) == .success else {
                return
            }

            let slot = frameSlotIndex
            frameSlotIndex = (frameSlotIndex + 1) % Self.maxInFlightFrames
            let rawBackdropTex = rawBackdropRing[slot]
            let foregroundTex = foregroundRing[slot]

            // Capture live backdrop (~60Hz CPU cadence during 120Hz ProMotion drags) & foreground into free slot
            isCapturing = true
            let now = CACurrentMediaTime()
            let shouldReRenderBackdrop = (now - lastBackdropCaptureTime >= (1.0 / 62.0)) || lastBackdropCaptureTime == 0
            captureBackdropStrip(mtkView: view, into: rawBackdropTex, reRenderCPU: shouldReRenderBackdrop)
            if shouldReRenderBackdrop {
                lastBackdropCaptureTime = now
            }
            captureForegroundStrip(into: foregroundTex)
            isCapturing = false

            // Final background-GPU safety check right before encoding/committing
            guard !isAppInBackground,
                  UIApplication.shared.applicationState != .background,
                  let cmdBuffer = commandQueue.makeCommandBuffer() else {
                inFlightSemaphore.signal()
                return
            }

            let semaphore = inFlightSemaphore
            cmdBuffer.addCompletedHandler { _ in
                semaphore.signal()
            }

            // Build exact 112-byte aligned uniforms shared across all 3 passes
            let stripW = Float(stripSize.width)
            let stripH = Float(stripSize.height)
            let dockW = Float(LiquidLoupePhysics.dockWidth(forContainerWidth: stripSize.width))
            let bottomM = Float(LiquidLoupePhysics.bottomMargin(safeAreaBottom: safeAreaBottom))
            let navHalfH = Float(LiquidLoupePhysics.barHeight * 0.5)
            let miniHalfH = Float(LiquidLoupePhysics.miniHeight * 0.5)
            let navCY = stripH - bottomM - navHalfH
            let miniCY = stripH - bottomM - Float(LiquidLoupePhysics.barHeight) - Float(LiquidLoupePhysics.dockGap) - miniHalfH

            let loupeCenter = physics.loupeCenterInStrip(
                containerWidth: stripSize.width,
                safeAreaBottom: safeAreaBottom
            )
            let loupeScale = physics.loupeScale
            let miniPressScale = Float(physics.miniPressScale)
            var uniforms = LiquidDockUniforms(
                stripAndBlur: SIMD4<Float>(
                    stripW,
                    stripH,
                    Float(glassConfig.barBlur * 0.55),
                    hasMiniPlayer ? 1.0 : 0.0
                ),
                navRect: SIMD4<Float>(
                    stripW * 0.5,
                    navCY,
                    dockW * 0.5,
                    navHalfH
                ),
                miniRect: SIMD4<Float>(
                    stripW * 0.5 + Float(bridge.miniSwipeOffsetX * 0.3),
                    miniCY,
                    dockW * 0.5 * miniPressScale,
                    miniHalfH * miniPressScale
                ),
                loupeGeom: SIMD4<Float>(
                    Float(loupeCenter.x),
                    Float(loupeCenter.y),
                    Float(loupeScale.width),
                    Float(loupeScale.height)
                ),
                opticsA: SIMD4<Float>(
                    Float(glassConfig.refraction),
                    Float(glassConfig.chromatic),
                    Float(glassConfig.bezelWidth),
                    Float(physics.clampedMorph)
                ),
                opticsB: SIMD4<Float>(
                    Float(glassConfig.tintOpacity / 100.0),
                    Float(glassConfig.saturation / 100.0),
                    glassConfig.overLight ? 1.0 : 0.0,
                    0.0
                ),
                touchRipple: SIMD4<Float>(
                    Float(physics.touchRippleCenter.x),
                    Float(physics.touchRippleCenter.y),
                    Float(physics.touchRippleProgress),
                    Float(physics.touchRippleEnergy)
                )
            )

            // Pass 1a: Separable Gaussian Blur Horizontal (rawBackdropTex -> blurHTex)
            let blurHDesc = MTLRenderPassDescriptor()
            blurHDesc.colorAttachments[0].texture = blurHTex
            blurHDesc.colorAttachments[0].loadAction = .dontCare
            blurHDesc.colorAttachments[0].storeAction = .store
            if let enc = cmdBuffer.makeRenderCommandEncoder(descriptor: blurHDesc) {
                enc.setRenderPipelineState(blurPipeline)
                enc.setFragmentTexture(rawBackdropTex, index: 0)
                enc.setFragmentBytes(&uniforms, length: MemoryLayout<LiquidDockUniforms>.stride, index: 0)
                enc.drawPrimitives(type: .triangleStrip, vertexStart: 0, vertexCount: 4)
                enc.endEncoding()
            }

            // Pass 1b: Separable Gaussian Blur Vertical (blurHTex -> blurVTex)
            uniforms.opticsB.w = 1.0
            let blurVDesc = MTLRenderPassDescriptor()
            blurVDesc.colorAttachments[0].texture = blurVTex
            blurVDesc.colorAttachments[0].loadAction = .dontCare
            blurVDesc.colorAttachments[0].storeAction = .store
            if let enc = cmdBuffer.makeRenderCommandEncoder(descriptor: blurVDesc) {
                enc.setRenderPipelineState(blurPipeline)
                enc.setFragmentTexture(blurHTex, index: 0)
                enc.setFragmentBytes(&uniforms, length: MemoryLayout<LiquidDockUniforms>.stride, index: 0)
                enc.drawPrimitives(type: .triangleStrip, vertexStart: 0, vertexCount: 4)
                enc.endEncoding()
            }

            // Pass 2: Dock Glass Backdrop + Curved Edge Refraction + Layer 2 Foreground -> compositedTex
            let compDesc = MTLRenderPassDescriptor()
            compDesc.colorAttachments[0].texture = compositedTex
            compDesc.colorAttachments[0].loadAction = .dontCare
            compDesc.colorAttachments[0].storeAction = .store
            if let enc = cmdBuffer.makeRenderCommandEncoder(descriptor: compDesc) {
                enc.setRenderPipelineState(compositePipeline)
                enc.setFragmentTexture(rawBackdropTex, index: 0)
                enc.setFragmentTexture(blurVTex, index: 1)
                enc.setFragmentTexture(foregroundTex, index: 2)
                enc.setFragmentBytes(&uniforms, length: MemoryLayout<LiquidDockUniforms>.stride, index: 0)
                enc.drawPrimitives(type: .triangleStrip, vertexStart: 0, vertexCount: 4)
                enc.endEncoding()
            }

            // Pass 3: Crystal-Clear Snell's Law Liquid Loupe Present -> MTKView Drawable
            presentPassDesc.colorAttachments[0].loadAction = .clear
            presentPassDesc.colorAttachments[0].clearColor = MTLClearColor(red: 0, green: 0, blue: 0, alpha: 0)
            presentPassDesc.colorAttachments[0].storeAction = .store
            if let enc = cmdBuffer.makeRenderCommandEncoder(descriptor: presentPassDesc) {
                enc.setRenderPipelineState(presentPipeline)
                enc.setFragmentTexture(compositedTex, index: 0)
                enc.setFragmentBytes(&uniforms, length: MemoryLayout<LiquidDockUniforms>.stride, index: 0)
                enc.drawPrimitives(type: .triangleStrip, vertexStart: 0, vertexCount: 4)
                enc.endEncoding()
            }

            cmdBuffer.present(drawable)
            cmdBuffer.commit()
        }
    }
}
