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

    /// Saving energy (on battery / Low Power Mode, with the option on): 30 fps, 75 % resolution.
    private var economy = false
    private var frameCount: UInt64 = 0

    /// Intel integrated graphics: economy always on (see PowerState.isWeakGPU).
    private lazy var weakGPU = PowerState.isWeakGPU(metalLayer.device)

    /// Dynamic resolution: if the GPU can't keep up, draw fewer pixels (down to half the
    /// resolution), and climb back slowly once it has room again. 1 on any Mac with headroom.
    private var dynamicScale: CGFloat = 1
    private var scaleCooldown = 0
    private var roomyChecks = 0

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

        // The thumbnail in System Settings runs in another process than the Options sheet
        DistributedNotificationCenter.default().addObserver(
            self,
            selector: #selector(optionsChangedElsewhere(_:)),
            name: Self.optionsChanged,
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
        if window == nil {
            // replaced views are kept by the host, and would go on drawing unseen
            shutDown()
        } else if !isAnimating, !bounds.isEmpty {
            // System Settings swaps in a new view for its thumbnail whenever the Options
            // sheet opens or closes, and never starts it
            startAnimation()
        }
    }

    override func viewDidChangeBackingProperties() {
        super.viewDidChangeBackingProperties()
        updateDrawableSize()
    }

    private func updateDrawableSize() {
        let scale = window?.backingScaleFactor ?? NSScreen.main?.backingScaleFactor ?? 2.0
        metalLayer.contentsScale = scale
        // saving energy or a struggling GPU: fewer pixels, and the layer scales them up to fill the display
        let k = (economy ? (weakGPU ? PowerState.weakGPUScale : PowerState.economyScale) : 1) * dynamicScale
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
        ensureRenderer()
    }

    override func stopAnimation() {
        super.stopAnimation()
        shutDown()
    }

    override func animateOneFrame() {
        guard !halted else { return }
        if frameCount % 30 == 0 {            // twice a second is plenty (the setting is read from disk)
            let saving = weakGPU || (RainOptions.powerSaving && PowerState.constrained)
            if saving != economy {
                economy = saving
                dynamicScale = 1
                scaleCooldown = 4
                updateDrawableSize()         // the renderer rebuilds its textures for the new size
            } else {
                adjustResolution()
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

    /// Checked twice a second: the frame's GPU time against what the frame rate allows.
    /// The GPU lowers its own clock when it has room, so a busy but fitting GPU is normal;
    /// only a frame that no longer fits at all (over budget) means it can't keep up.
    /// Down quickly (10 % steps), back up slowly (5 %, after 3 s with plenty of room).
    private func adjustResolution() {
        guard !isPreview, let renderer else { return }
        if scaleCooldown > 0 { scaleCooldown -= 1; return }          // let a new size settle first
        let gpu = renderer.gpuFrameTime
        guard gpu > 0 else { return }
        let budget = (economy ? 2.0 : 1.0) / 60.0
        var next = dynamicScale
        if gpu > budget * 1.05 {
            next = max(0.5, dynamicScale - 0.1)
            roomyChecks = 0
        } else if gpu < budget * 0.5 && dynamicScale < 1 {
            roomyChecks += 1
            if roomyChecks >= 6 { next = min(1, dynamicScale + 0.05); roomyChecks = 0 }
        } else {
            roomyChecks = 0
        }
        if abs(next - dynamicScale) > 0.001 {
            dynamicScale = next
            scaleCooldown = 4
            updateDrawableSize()
        }
    }

    /// A new renderer per run also means a new random street every time.
    private func ensureRenderer() {
        guard renderer == nil else { return }
        updateDrawableSize()
        let stored = Self.storedScene()
        shown = stored
        renderer = RainRenderer(layer: metalLayer,
                                bundle: Bundle(for: RainView.self),
                                isPreview: isPreview,
                                scene: stored.scene,
                                settings: stored.settings,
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

    @objc private func screenSaverWillStop(_ note: Notification) {
        // The small thumbnail in System Settings keeps running.
        guard !isPreview else { return }
        shutDown()
    }

    // MARK: - Options

    private static let optionsChanged = Notification.Name("com.mariuszostrowski.Rain.optionsChanged")

    /// Tells the saver's views in other processes that an option was changed here.
    private static func announceOptionsChange() {
        DistributedNotificationCenter.default().postNotificationName(optionsChanged, object: nil,
                                                                     userInfo: nil, deliverImmediately: true)
    }

    @objc private func optionsChangedElsewhere(_ note: Notification) {
        // a moment for the stored settings to arrive in this process
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) { [weak self] in
            guard let self, let renderer = self.renderer else { return }
            renderer.clockEnabled = RainOptions.showClock
            renderer.heavyRain = RainOptions.heavyRain
            renderer.stillCamera = RainOptions.stillCamera
            PowerState.invalidate()
            guard self.shown != Self.storedScene() else { return }      // also true of the process that said so
            self.renderer = nil         // rebuilt from the stored settings on the next frame
            self.lastTimestamp = 0
        }
    }

    /// What the renderer was built from, to tell whether a change concerns it.
    private struct Shown: Equatable {
        var scene: RainScene
        var settings: RainSettings
        var differentViews: Bool
    }
    private var shown: Shown?
    private static func storedScene() -> Shown {
        Shown(scene: RainOptions.scene, settings: RainSettings.load(), differentViews: RainOptions.differentViews)
    }

    private static var optionsSheet: RainOptionsSheet?

    override var hasConfigureSheet: Bool { true }

    /// A fresh sheet for every request. Reusing one window is fragile: if System Settings
    /// lost track of the previous one (closed without Done, a preview in between, a
    /// restarted host), handing the same window back silently shows nothing. The old one
    /// is dismissed first and the new one kept alive here until the next request.
    override var configureSheet: NSWindow? {
        rainLog.debug("options sheet requested (previous still visible: \(Self.optionsSheet?.window.isVisible ?? false))")
        if #available(macOS 27, *) { return freshConfigureSheet() }
        if let old = Self.optionsSheet, !old.isDismissed { old.dismiss() }
        let sheet = RainOptionsSheet()
        Self.optionsSheet = sheet
        connect(sheet)
        return sheet.window
    }

    private func connect(_ sheet: RainOptionsSheet) {
        // every live view (the thumbnail in System Settings included) reacts immediately
        sheet.onClockChange = { on in
            for view in RainView.instances.allObjects { view.renderer?.clockEnabled = on }
            Self.announceOptionsChange()
        }
        sheet.onStillCameraChange = { on in
            for view in RainView.instances.allObjects { view.renderer?.stillCamera = on }
            Self.announceOptionsChange()
        }
        sheet.onHeavyRainChange = { on in
            for view in RainView.instances.allObjects { view.renderer?.heavyRain = on }
            Self.announceOptionsChange()
        }
        sheet.onPowerSavingChange = { _ in
            PowerState.invalidate()          // takes effect on the next frame
            Self.announceOptionsChange()
        }
        sheet.onDifferentViewsChange = { _ in
            for view in RainView.instances.allObjects where view.renderer != nil {
                view.renderer = nil          // rebuilt on the next frame with its new seed
                view.lastTimestamp = 0
            }
            Self.announceOptionsChange()
        }
        sheet.onSceneChange = { _ in
            for view in RainView.instances.allObjects where view.renderer != nil {
                view.renderer = nil          // rebuilt with the new scene on the next frame
                view.lastTimestamp = 0
            }
            Self.announceOptionsChange()
        }
    }

    // Bookkeeping for macOS 27. System Settings makes one view per showing of its screen
    // saver dialog and asks that view for every sheet, so requests are counted per view.
    private var sheetRequests = 0
    private static var lastSheetRequest: CFTimeInterval = 0
    private static var primer: NSWindow?
    private static var sheetView: ObjectIdentifier?
    private static var ownOptions: RainOptionsSheet?

    /// On macOS 27, System Settings runs a sheet properly only the first time it asks a
    /// view for one, dismissing the previous sheet first or not. On later clicks of
    /// Options it still asks, and reports nothing wrong, but the sheet never reaches the
    /// screen, unless this process has just put a window of its own in front. So every
    /// request gets a new sheet, and every one after the first is primed with an
    /// invisible window, which stays until that sheet is closed.
    private func freshConfigureSheet() -> NSWindow? {
        let now = CACurrentMediaTime()
        if now - Self.lastSheetRequest < 1.0, let sheet = Self.optionsSheet {
            return sheet.window     // asked twice for the same click
        }
        Self.lastSheetRequest = now

        // Only the first view to be asked in this process gets its sheets onto the screen.
        // A later one, made when the screen saver dialog is opened again, does not: there
        // the options go straight into a window of this process.
        if Self.sheetView == nil { Self.sheetView = ObjectIdentifier(self) }
        if Self.sheetView != ObjectIdentifier(self) {
            showOptionsWindow()
            return Self.decoySheet()
        }
        sheetRequests += 1

        if sheetRequests > 1 {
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

        let sheet = RainOptionsSheet(oneShot: true)
        connect(sheet)
        Self.optionsSheet = sheet

        // The primer has to stay for as long as the sheet is up: taking it away ends the
        // sheet. So wait until the sheet has come and gone again. And if the sheet does
        // not come at all (as after the screen saver dialog has been closed and opened
        // again), the options are shown in a window of this process instead.
        let primer = sheetRequests > 1 ? Self.primer : nil
        let window = sheet.window
        var shown = false
        var ticks = 0
        Timer.scheduledTimer(withTimeInterval: 0.25, repeats: true) { [weak self] timer in
            ticks += 1
            if window.isVisible { shown = true }
            let superseded = Self.optionsSheet !== sheet
            let gone = shown && !window.isVisible
            // shown as far as this process can tell, but not on any screen
            let judged = ticks >= 4     // a sheet that is coming is on screen well before this
            let stranded = judged && window.isVisible && !window.occlusionState.contains(.visible)
            let neverCame = (!shown && ticks >= 6) || stranded
            guard superseded || gone || neverCame || (shown && judged && primer == nil) else { return }
            timer.invalidate()
            primer?.orderOut(nil)
            if let primer, Self.primer === primer { Self.primer = nil }
            if neverCame && !superseded {
                if stranded {
                    // let go of the sheet, so that System Settings will ask again next time
                    if let parent = window.sheetParent { parent.endSheet(window) }
                    window.orderOut(nil)
                }
                self?.showOptionsWindow()
            }
        }
        return sheet.window
    }

    /// The options in a window of their own, for when System Settings does not show the
    /// sheet. It is put where the sheet would have been: over the System Settings window.
    private func showOptionsWindow() {
        if let open = Self.ownOptions, open.window.isVisible {
            open.window.orderFrontRegardless()
            return
        }
        let sheet = RainOptionsSheet(oneShot: true)
        connect(sheet)
        Self.ownOptions = sheet
        let window = sheet.window
        window.isReleasedWhenClosed = false
        window.title = "Rain"
        window.level = .modalPanel
        if let settings = Self.settingsWindowFrame() {
            var origin = NSPoint(x: settings.midX - window.frame.width / 2,
                                 y: settings.midY - window.frame.height / 2)
            if let screen = NSScreen.screens.first(where: { $0.frame.intersects(settings) })?.visibleFrame {
                origin.x = min(max(origin.x, screen.minX), screen.maxX - window.frame.width)
                origin.y = min(max(origin.y, screen.minY), screen.maxY - window.frame.height)
            }
            window.setFrameOrigin(origin)
        } else {
            window.center()
        }
        NSApp.activate(ignoringOtherApps: true)
        window.makeKeyAndOrderFront(nil)
        window.orderFrontRegardless()
    }

    /// Something to hand System Settings when the options are in a window of our own. It
    /// stops asking after being given no sheet at all, and also while it believes one is
    /// still up. So it gets an invisible one, which is ended as soon as it is attached.
    private static func decoySheet() -> NSWindow {
        let decoy = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 1, height: 1),
                             styleMask: [.borderless], backing: .buffered, defer: true)
        decoy.isReleasedWhenClosed = false
        decoy.isOpaque = false
        decoy.backgroundColor = .clear
        decoy.hasShadow = false
        decoy.ignoresMouseEvents = true
        var ticks = 0
        Timer.scheduledTimer(withTimeInterval: 0.1, repeats: true) { timer in
            ticks += 1
            let attached = decoy.sheetParent != nil
            guard attached || ticks >= 30 else { return }
            timer.invalidate()
            decoy.sheetParent?.endSheet(decoy)
            decoy.orderOut(nil)
        }
        return decoy
    }

    /// The frontmost window of System Settings, in screen coordinates.
    private static func settingsWindowFrame() -> NSRect? {
        guard let list = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID)
                as? [[String: Any]], let top = NSScreen.screens.first?.frame.maxY else { return nil }
        for info in list {      // front to back
            guard info[kCGWindowLayer as String] as? Int == 0,
                  let pid = info[kCGWindowOwnerPID as String] as? pid_t,
                  NSRunningApplication(processIdentifier: pid)?.bundleIdentifier == "com.apple.systempreferences",
                  let bounds = info[kCGWindowBounds as String] as? NSDictionary,
                  let rect = CGRect(dictionaryRepresentation: bounds), rect.width > 300, rect.height > 200
            else { continue }
            return NSRect(x: rect.minX, y: top - rect.maxY, width: rect.width, height: rect.height)
        }
        return nil
    }
}
