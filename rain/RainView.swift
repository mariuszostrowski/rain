//
//  RainView.swift
//  rain
//
//  Screen saver entry point. Hosts a CAMetalLayer and drives RainRenderer.
//

import ScreenSaver
import QuartzCore
import Metal

@objc(RainView)
final class RainView: ScreenSaverView {

    /// legacyScreenSaver creates a new view on every activation without releasing
    /// the old ones, so live instances are tracked to shut stale ones down.
    private static let instances = NSHashTable<RainView>.weakObjects()

    private let metalLayer = CAMetalLayer()
    private var renderer: RainRenderer?
    private var lastTimestamp: CFTimeInterval = 0
    private var halted = false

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
        renderer?.clockEnabled = RainOptions.showClock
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

    private var optionsSheet: RainOptionsSheet?

    // Options sheet bookkeeping, shared by all views in this host process
    private static var sheetRequests = 0
    private static var lastSheetRequest: CFTimeInterval = 0
    private static var lastSheet: NSWindow?
    private static var primer: NSWindow?

    override var hasConfigureSheet: Bool { true }

    /// System Settings runs the sheet properly only the first time it asks a host process
    /// for one. On later clicks of Options it still asks, and reports nothing wrong, but the
    /// sheet never reaches the screen, unless this process has just put a window of its
    /// own in front. So every request after the first is primed with an invisible window,
    /// which stays until that sheet is closed.
    override var configureSheet: NSWindow? {
        let now = CACurrentMediaTime()
        if now - Self.lastSheetRequest < 1.0, let sheet = Self.lastSheet {
            return sheet            // asked twice for the same click
        }
        Self.lastSheetRequest = now
        Self.sheetRequests += 1

        if Self.sheetRequests > 1 {
            // borderless and clear: a titled window keeps its glass backing even at alpha 0
            let primer = NSPanel(contentRect: NSRect(x: 0, y: 0, width: 1, height: 1),
                                 styleMask: [.borderless], backing: .buffered, defer: true)
            primer.isReleasedWhenClosed = false
            primer.isOpaque = false
            primer.backgroundColor = .clear
            primer.hasShadow = false
            primer.alphaValue = 0
            primer.ignoresMouseEvents = true
            primer.level = .modalPanel
            primer.hidesOnDeactivate = false
            primer.center()
            NSApp.activate(ignoringOtherApps: true)
            primer.makeKeyAndOrderFront(nil)
            primer.orderFrontRegardless()
            Self.primer?.orderOut(nil)
            Self.primer = primer
        }

        let sheet = RainOptionsSheet(onChange: { [weak self] on in
            // the live thumbnail in System Settings reacts immediately
            self?.renderer?.clockEnabled = on
        }, onSceneChange: { [weak self] in
            self?.settingsChanged()
        })
        optionsSheet = sheet
        Self.lastSheet = sheet.window

        // The primer has to stay for as long as the sheet is up: taking it away ends the
        // sheet. So wait until the sheet has come and gone again.
        if let primer = Self.primer {
            let window = sheet.window
            var shown = false
            var ticks = 0
            Timer.scheduledTimer(withTimeInterval: 0.25, repeats: true) { timer in
                ticks += 1
                if window.isVisible { shown = true }
                let gone = shown && !window.isVisible
                let neverCame = !shown && ticks > 20
                guard gone || neverCame || Self.primer !== primer else { return }
                timer.invalidate()
                primer.orderOut(nil)
                if Self.primer === primer { Self.primer = nil }
            }
        }
        return sheet.window
    }

    /// Running views rebuild their renderer, so the preview shows the new scene at once.
    private func settingsChanged() {
        for view in Self.instances.allObjects { view.renderer = nil }
    }
}
