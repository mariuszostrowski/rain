//
//  RainView.swift
//  rain
//
//  Screen saver entry point. Hosts a CAMetalLayer and drives RainRenderer.
//

import ScreenSaver
import QuartzCore
import Metal
import notify
import os

@objc(RainView)
final class RainView: ScreenSaverView {

    /// legacyScreenSaver creates a new view on every activation without releasing
    /// the old ones, so live instances are tracked to shut stale ones down.
    private static let instances = NSHashTable<RainView>.weakObjects()

    /// One activation spans every display: all screens started within a few seconds
    /// of the first one share the seed, so they show the same randomly built scene.
    /// The window is fixed from the first screen's start — it must not slide, or a
    /// long-lived host process would keep handing out the same seed forever.
    private static var sharedSeed: UInt64 = 0
    private static var sharedSeedStart: CFTimeInterval = -1_000

    private static func activationSeed() -> UInt64 {
        let now = CACurrentMediaTime()
        if now - sharedSeedStart > 3 {
            sharedSeed = UInt64.random(in: 1...UInt64.max)
            sharedSeedStart = now
        }
        return sharedSeed
    }

    /// This run's seed, taken once when the run starts.
    private var runSeed: UInt64?

    /// The seed this view builds its world from: the activation's shared seed, so all
    /// displays show the same scene, or — with "Different view on each display" — that
    /// seed mixed with the display's own number, so each one gets its own random take.
    private func worldSeed() -> UInt64 {
        let base = runSeed ?? UInt64.random(in: 1...UInt64.max)
        guard !isPreview, RainOptions.differentViews, let id = displayID else { return base }
        var z = base &+ UInt64(id) &* 0x9E37_79B9_7F4A_7C15          // splitmix64 step
        z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
        z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
        return (z ^ (z >> 31)) | 1
    }

    /// The display this view is on (nil while it is not in a window yet).
    private var displayID: UInt32? {
        (window?.screen?.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber)?.uint32Value
    }

    private let metalLayer = CAMetalLayer()
    private var renderer: RainRenderer?
    private var lastTimestamp: CFTimeInterval = 0
    private var halted = false
    private var optionNotificationTokens: [Int32] = []

    /// Saving energy (on battery / Low Power Mode, with the option on): 30 fps, 75 % resolution.
    private var economy = false
    private var frameCount: UInt64 = 0

    override init?(frame: NSRect, isPreview: Bool) {
        super.init(frame: frame, isPreview: isPreview)
        commonInit()
    }

    required init?(coder: NSCoder) {
        super.init(coder: coder)
        commonInit()
    }

    deinit {
        for token in optionNotificationTokens { notify_cancel(token) }
        DistributedNotificationCenter.default().removeObserver(self)
    }

    private func commonInit() {
        animationTimeInterval = 1.0 / 60.0

        metalLayer.device = MTLCreateSystemDefaultDevice()
        metalLayer.pixelFormat = .bgra8Unorm_srgb
        metalLayer.framebufferOnly = true
        metalLayer.isOpaque = true
        metalLayer.maximumDrawableCount = 3
        metalLayer.backgroundColor = NSColor.black.cgColor
        wantsLayer = true
        updateDrawableSize()

        Self.instances.add(self)

        // legacyScreenSaver (macOS 14+) does not reliably call stopAnimation;
        // this notification is the dependable "dismissed" signal.
        DistributedNotificationCenter.default().addObserver(
            self,
            selector: #selector(screenSaverWillStop(_:)),
            name: Notification.Name("com.apple.screensaver.willstop"),
            object: nil)

        // System Settings can run the options sheet and the preview in separate
        // legacyScreenSaver processes; preferences alone do not reach the live view.
        observeOptionChanges()
    }

    private func observeOptionChanges() {
        for key in RainOptionNotification.keys {
            var token: Int32 = 0
            let status = notify_register_dispatch(RainOptionNotification.name(for: key),
                                                  &token, DispatchQueue.main) { [weak self] _ in
                self?.applyOptionsChange(key)
            }
            if status == 0 { optionNotificationTokens.append(token) }
        }
    }

    // MARK: - Layer

    override func makeBackingLayer() -> CALayer { metalLayer }
    override var wantsUpdateLayer: Bool { true }
    override func updateLayer() { /* Metal renders into the layer */ }
    override func draw(_ rect: NSRect) { /* Metal renders into the layer */ }

    override func setFrameSize(_ newSize: NSSize) {
        super.setFrameSize(newSize)
        updateDrawableSize()
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        updateDrawableSize()
    }

    override func viewDidChangeBackingProperties() {
        super.viewDidChangeBackingProperties()
        updateDrawableSize()
    }

    private func updateDrawableSize() {
        let scale = window?.backingScaleFactor ?? NSScreen.main?.backingScaleFactor ?? 2.0
        metalLayer.contentsScale = scale
        // saving energy: fewer pixels, and the layer scales them up to fill the display
        let k = economy ? PowerState.economyScale : 1
        metalLayer.drawableSize = CGSize(width: max(1, (bounds.width * scale * k).rounded()),
                                         height: max(1, (bounds.height * scale * k).rounded()))
    }

    // MARK: - Animation

    override func startAnimation() {
        super.startAnimation()
        // A fresh run makes an older instance stale only on the same display —
        // with several displays, each one has its own live instance.
        if !isPreview, let mine = displayID {
            for view in Self.instances.allObjects
            where view !== self && !view.isPreview && view.displayID == mine {
                view.shutDown()
            }
        }
        halted = false
        lastTimestamp = 0
        runSeed = isPreview ? UInt64.random(in: 1...UInt64.max) : Self.activationSeed()
        // A preview host can outlive the options sheet process, so re-read the
        // preferences at the start of every run instead of trusting its cache.
        RainOptions.refresh()
        ensureRenderer()
    }

    override func stopAnimation() {
        super.stopAnimation()
        shutDown()
    }

    override func animateOneFrame() {
        guard !halted else { return }
        if frameCount % 30 == 0 {            // twice a second is plenty (the setting is read from disk)
            let saving = RainOptions.powerSaving && PowerState.constrained
            if saving != economy {
                economy = saving
                updateDrawableSize()         // the renderer rebuilds its textures for the new size
            }
        }
        frameCount &+= 1
        if economy && frameCount % 2 == 1 { return }   // every other frame: 30 fps
        ensureRenderer()
        guard let renderer else { return }
        let now = CACurrentMediaTime()
        let dt = lastTimestamp == 0 ? 1.0 / 60.0 : now - lastTimestamp
        lastTimestamp = now
        renderer.render(dt: Float(min(max(dt, 0.0), 0.1)))
    }

    /// A new renderer per run also means a new random street every time.
    private func ensureRenderer() {
        guard renderer == nil else { return }
        updateDrawableSize()
        renderer = RainRenderer(layer: metalLayer,
                                bundle: Bundle(for: RainView.self),
                                isPreview: isPreview,
                                scene: RainOptions.scene,
                                worldSeed: worldSeed())
        renderer?.clockEnabled = RainOptions.showClock
        renderer?.heavyRain = RainOptions.heavyRain
        renderer?.stillCamera = RainOptions.stillCamera
    }

    /// Stops drawing and releases GPU resources; the view can be restarted later.
    private func shutDown() {
        halted = true
        renderer = nil
        runSeed = nil
    }

    private func applyOptionsChange(_ key: String) {
        rainLog.debug("options changed: \(key, privacy: .public)")
        RainOptions.refresh()
        rainLog.debug("options now: scene=\(RainOptions.scene.rawValue, privacy: .public) clock=\(RainOptions.showClock)")
        switch key {
        case RainOptionKey.showClock:
            renderer?.clockEnabled = RainOptions.showClock
        case RainOptionKey.heavyRain:
            renderer?.heavyRain = RainOptions.heavyRain
        case RainOptionKey.stillCamera:
            renderer?.stillCamera = RainOptions.stillCamera
        case RainOptionKey.scene, RainOptionKey.differentViews:
            // These change which world is built, so the next frame starts a new renderer.
            renderer = nil
            lastTimestamp = 0
        case RainOptionKey.powerSaving:
            PowerState.invalidate()
        default:
            renderer?.clockEnabled = RainOptions.showClock
            renderer?.heavyRain = RainOptions.heavyRain
            renderer?.stillCamera = RainOptions.stillCamera
            renderer = nil
            lastTimestamp = 0
        }
    }

    @objc private func screenSaverWillStop(_ note: Notification) {
        // The small thumbnail in System Settings keeps running.
        guard !isPreview else { return }
        shutDown()
    }

    // MARK: - Options

    private static var optionsSheet: RainOptionsSheet?

    override var hasConfigureSheet: Bool { true }

    /// A fresh sheet for every request. Reusing one window is fragile: if System Settings
    /// lost track of the previous one (closed without Done, a preview in between, a
    /// restarted host), handing the same window back silently shows nothing. The old one
    /// is dismissed first and the new one kept alive here until the next request.
    override var configureSheet: NSWindow? {
        rainLog.debug("options sheet requested (previous still visible: \(Self.optionsSheet?.window.isVisible ?? false))")
        if let old = Self.optionsSheet, !old.isDismissed { old.dismiss() }
        let sheet = RainOptionsSheet()
        Self.optionsSheet = sheet
        // every live view (the thumbnail in System Settings included) reacts immediately
        sheet.onClockChange = { on in
            for view in RainView.instances.allObjects { view.renderer?.clockEnabled = on }
        }
        sheet.onStillCameraChange = { on in
            for view in RainView.instances.allObjects { view.renderer?.stillCamera = on }
        }
        sheet.onHeavyRainChange = { on in
            for view in RainView.instances.allObjects { view.renderer?.heavyRain = on }
        }
        sheet.onPowerSavingChange = { _ in
            PowerState.invalidate()          // takes effect on the next frame
        }
        sheet.onDifferentViewsChange = { _ in
            for view in RainView.instances.allObjects where view.renderer != nil {
                view.renderer = nil          // rebuilt on the next frame with its new seed
                view.lastTimestamp = 0
            }
        }
        sheet.onSceneChange = { _ in
            for view in RainView.instances.allObjects where view.renderer != nil {
                view.renderer = nil          // rebuilt with the new scene on the next frame
                view.lastTimestamp = 0
            }
        }
        return sheet.window
    }
}
