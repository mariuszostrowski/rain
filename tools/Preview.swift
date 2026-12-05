//
//  Preview.swift
//
//  Runs the built Rain.saver in an ordinary window, so that changes can be looked at
//  without installing the saver. Started by preview.sh; not part of the saver itself.
//
//  Keys: 1 street · 2 city park, summer · 3 city park, autumn · 4 river · 5 Tokyo · 6 skyscrapers
//        7 landing · 8 airport · 9 traffic · R new random scene
//        H heavy rain · O options sheet · F full screen · ⌘Q quit
//  The city park's settings, the same ones as the sliders in the options sheet; each key
//  steps through a few levels:
//        A daylight · W light from the window · L lamps · T number of trees
//

import AppKit
import ScreenSaver

final class PreviewController: NSObject, NSApplicationDelegate {

    private let saverClass: ScreenSaverView.Type
    private let defaults: UserDefaults?
    private var window: NSWindow!
    private var saver: ScreenSaverView?

    // Levels to step through, and where each key stands. The standard look is 1.0,
    // and for the window light 0: off.
    private static let daylightLevels: [Double] = [0.55, 0.75, 1.0, 1.3, 1.7]
    private static let windowLevels: [Double] = [0.0, 0.5, 1.0, 1.8, 3.0]
    private static let lampLevels: [Double] = [0.4, 0.7, 1.0, 1.4, 2.0]
    private static let densityLevels: [Double] = [0.5, 0.75, 1.0, 1.4, 2.0]
    private var daylight = 2, windowLight = 0, lampLight = 2, density = 2

    init(saverClass: ScreenSaverView.Type, module: String) {
        self.saverClass = saverClass
        self.defaults = ScreenSaverDefaults(forModuleWithName: module)
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 1280, height: 800),
                          styleMask: [.titled, .closable, .miniaturizable, .resizable],
                          backing: .buffered, defer: false)
        defaults?.set(Int.random(in: 1...Int(Int32.max)), forKey: "previewSeed")
        readLevels()
        showLevels()
        window.collectionBehavior = [.fullScreenPrimary]
        window.center()
        buildMenu()
        reload()
        window.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)

        if let seconds = ProcessInfo.processInfo.environment["RAIN_PREVIEW_QUIT_AFTER"].flatMap(Double.init) {
            DispatchQueue.main.asyncAfter(deadline: .now() + seconds) { NSApp.terminate(nil) }
        }
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { true }

    private func buildMenu() {
        let main = NSMenu()
        let appItem = NSMenuItem()
        let appMenu = NSMenu()
        appMenu.addItem(withTitle: "Quit Rain Preview", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        appItem.submenu = appMenu
        main.addItem(appItem)

        let sceneItem = NSMenuItem()
        let scene = NSMenu(title: "Scene")
        func add(_ title: String, _ action: Selector, _ key: String) {
            let item = scene.addItem(withTitle: title, action: action, keyEquivalent: key)
            item.keyEquivalentModifierMask = []
            item.target = self
        }
        add("Street", #selector(showStreet), "1")
        add("City Park, summer", #selector(showSummer), "2")
        add("City Park, autumn", #selector(showAutumn), "3")
        add("River", #selector(showRiver), "4")
        add("Tokyo", #selector(showTokyo), "5")
        add("Skyscrapers", #selector(showTowers), "6")
        add("Landing", #selector(showLanding), "7")
        add("Airport", #selector(showAirport), "8")
        add("Traffic", #selector(showTraffic), "9")
        scene.addItem(.separator())
        add("New random scene", #selector(newScene), "r")
        add("Heavy rain on/off", #selector(toggleHeavyRain), "h")
        add("Options…", #selector(showOptions), "o")
        add("Full screen", #selector(toggleFullScreen), "f")
        scene.addItem(.separator())
        add("City Park: next daylight level", #selector(nextDaylight), "a")
        add("City Park: next window light level", #selector(nextWindowLight), "w")
        add("City Park: next lamp level", #selector(nextLamps), "l")
        add("City Park: next density", #selector(nextDensity), "t")
        sceneItem.submenu = scene
        main.addItem(sceneItem)
        NSApp.mainMenu = main
    }

    /// A new view means a new renderer, and with it a newly generated scene.
    private func reload() {
        saver?.stopAnimation()
        saver?.removeFromSuperview()
        guard let content = window.contentView,
              let view = saverClass.init(frame: content.bounds, isPreview: false) else { return }
        view.autoresizingMask = [.width, .height]
        content.addSubview(view)
        view.startAnimation()
        saver = view
    }

    /// Scenes by the names RainScene stores them under.
    private func choose(scene: String, season: Int? = nil) {
        defaults?.set(scene, forKey: "Scene")
        if let season { defaults?.set(season, forKey: "season") }
        defaults?.synchronize()
        reload()
    }

    @objc private func showStreet() { choose(scene: "street") }
    @objc private func showSummer() { choose(scene: "trees", season: 0) }
    @objc private func showAutumn() { choose(scene: "trees", season: 1) }
    @objc private func showRiver() { choose(scene: "river") }
    @objc private func showTokyo() { choose(scene: "tokyo") }
    @objc private func showTowers() { choose(scene: "towers") }
    @objc private func showLanding() { choose(scene: "landing") }
    @objc private func showAirport() { choose(scene: "airport") }
    @objc private func showTraffic() { choose(scene: "traffic") }
    /// A different scene; the lighting keys then keep it, so that levels can be compared.
    @objc private func newScene() {
        defaults?.set(Int.random(in: 1...Int(Int32.max)), forKey: "previewSeed")
        defaults?.synchronize()
        reload()
    }

    @objc private func toggleHeavyRain() {
        defaults?.set(!(defaults?.bool(forKey: "HeavyRain") ?? false), forKey: "HeavyRain")
        defaults?.synchronize()
        reload()
    }

    @objc private func nextDaylight() { daylight = (daylight + 1) % Self.daylightLevels.count; applyLevels() }
    @objc private func nextWindowLight() { windowLight = (windowLight + 1) % Self.windowLevels.count; applyLevels() }
    @objc private func nextLamps() { lampLight = (lampLight + 1) % Self.lampLevels.count; applyLevels() }
    @objc private func nextDensity() { density = (density + 1) % Self.densityLevels.count; applyLevels() }

    private func applyLevels() {
        defaults?.set(Self.daylightLevels[daylight], forKey: "daylight")
        defaults?.set(Self.windowLevels[windowLight], forKey: "windowLight")
        defaults?.set(Self.lampLevels[lampLight], forKey: "lamps")
        defaults?.set(Self.densityLevels[density], forKey: "density")
        defaults?.synchronize()
        showLevels()
        reload()
    }

    /// Starts each key at the level nearest to what is stored, e.g. from the options sheet.
    private func readLevels() {
        func nearest(_ key: String, _ levels: [Double], _ standard: Double) -> Int {
            let value = (defaults?.object(forKey: key) as? NSNumber)?.doubleValue ?? standard
            return levels.indices.min { abs(levels[$0] - value) < abs(levels[$1] - value) } ?? 0
        }
        daylight = nearest("daylight", Self.daylightLevels, 1)
        windowLight = nearest("windowLight", Self.windowLevels, 0)
        lampLight = nearest("lamps", Self.lampLevels, 1)
        density = nearest("density", Self.densityLevels, 1)
    }

    private func showLevels() {
        func stored(_ key: String, _ standard: Double) -> Double {
            (defaults?.object(forKey: key) as? NSNumber)?.doubleValue ?? standard
        }
        window.title = String(format: "Rain preview  ·  A daylight %.2f  ·  W window light %.2f  ·  L lamps %.2f  ·  T trees %.2f  ·  1–9 scene  R new  O options  F full screen",
                              stored("daylight", 1), stored("windowLight", 0), stored("lamps", 1), stored("density", 1))
    }

    @objc private func toggleFullScreen() { window.toggleFullScreen(nil) }

    @objc private func showOptions() {
        guard let saver, saver.hasConfigureSheet, let sheet = saver.configureSheet else { return }
        window.beginSheet(sheet) { [weak self] _ in
            self?.readLevels()
            self?.showLevels()
        }
    }
}

guard CommandLine.arguments.count > 1,
      let bundle = Bundle(path: CommandLine.arguments[1]), bundle.load(),
      let saverClass = bundle.principalClass as? ScreenSaverView.Type else {
    FileHandle.standardError.write("usage: Preview <path to Rain.saver>\n".data(using: .utf8)!)
    exit(1)
}

let app = NSApplication.shared
let controller = PreviewController(saverClass: saverClass, module: bundle.bundleIdentifier ?? "Rain")
app.delegate = controller
app.setActivationPolicy(.regular)
app.run()
