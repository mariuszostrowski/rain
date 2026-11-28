//
//  RainView.swift
//  rain
//
//  Screen saver entry point. Hosts a CAMetalLayer and drives RainRenderer.
//

import ScreenSaver
import QuartzCore
import Metal
import os

@objc(RainView)
final class RainView: ScreenSaverView {

    /// legacyScreenSaver creates a new view on every activation without releasing
    /// the old ones, so live instances are tracked to shut stale ones down.
    private static let instances = NSHashTable<RainView>.weakObjects()

    private let metalLayer = CAMetalLayer()
    private var renderer: RainRenderer?
    private var lastTimestamp: CFTimeInterval = 0
    private var halted = false
    private var configureController: ConfigureSheetController?

    // Options sheet bookkeeping, shared by all views in this host process
    private static var sheetRequests = 0
    private static var lastSheetRequest: CFTimeInterval = 0
    private static var lastSheet: NSWindow?

    override init?(frame: NSRect, isPreview: Bool) {
        super.init(frame: frame, isPreview: isPreview)
        commonInit()
    }

    required init?(coder: NSCoder) {
        super.init(coder: coder)
        commonInit()
    }

    deinit {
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
        metalLayer.drawableSize = CGSize(width: max(1, bounds.width * scale),
                                         height: max(1, bounds.height * scale))
    }

    // MARK: - Animation

    override func startAnimation() {
        super.startAnimation()
        // A fresh full-screen run makes every older full-screen instance stale.
        if !isPreview {
            for view in Self.instances.allObjects where view !== self && !view.isPreview {
                view.shutDown()
            }
        }
        halted = false
        lastTimestamp = 0
        ensureRenderer()
    }

    override func stopAnimation() {
        super.stopAnimation()
        shutDown()
    }

    override func animateOneFrame() {
        guard !halted else { return }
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
                                settings: RainSettings.load())
    }

    /// Stops drawing and releases GPU resources; the view can be restarted later.
    private func shutDown() {
        halted = true
        renderer = nil
    }

    @objc private func screenSaverWillStop(_ note: Notification) {
        // The small thumbnail in System Settings keeps running.
        guard !isPreview else { return }
        shutDown()
    }

    // MARK: - Options

    override var hasConfigureSheet: Bool { true }

    /// System Settings runs the sheet properly only the first time it asks a host process
    /// for one. On later clicks of Options it still asks, and reports nothing wrong, but the
    /// sheet never reaches the screen, unless this process has just put a window of its
    /// own in front. So every request after the first is primed with an invisible window.
    override var configureSheet: NSWindow? {
        let now = CACurrentMediaTime()
        if now - Self.lastSheetRequest < 1.0, let sheet = Self.lastSheet {
            return sheet            // asked twice for the same click
        }
        Self.lastSheetRequest = now
        Self.sheetRequests += 1

        if Self.sheetRequests > 1 {
            let primer = NSPanel(contentRect: NSRect(x: 0, y: 0, width: 340, height: 140),
                                 styleMask: [.titled], backing: .buffered, defer: true)
            primer.isReleasedWhenClosed = false
            primer.alphaValue = 0
            primer.ignoresMouseEvents = true
            primer.level = .modalPanel
            primer.hidesOnDeactivate = false
            primer.center()
            NSApp.activate(ignoringOtherApps: true)
            primer.makeKeyAndOrderFront(nil)
            primer.orderFrontRegardless()
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) { primer.orderOut(nil) }
        }

        let controller = ConfigureSheetController { [weak self] in self?.settingsChanged() }
        controller.reload()
        configureController = controller
        Self.lastSheet = controller.window

        let request = Self.sheetRequests
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.8) {
            let w = controller.window
            os_log("Rain options request %{public}d: visible=%{public}d onScreen=%{public}d parent=%{public}d frame=%{public}@",
                   request, w.isVisible ? 1 : 0, w.occlusionState.contains(.visible) ? 1 : 0,
                   w.sheetParent == nil ? 0 : 1, NSStringFromRect(w.frame))
        }
        return controller.window
    }

    /// Running views rebuild their renderer, so the preview shows the new scene at once.
    private func settingsChanged() {
        for view in Self.instances.allObjects { view.renderer = nil }
    }
}
