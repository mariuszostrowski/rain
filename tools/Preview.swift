//
//  Preview.swift
//
//  Runs the built Rain.saver in an ordinary window, so that changes can be looked at
//  without installing the saver. Started by preview.sh; not part of the saver itself.
//
//  Keys: 1 street · 2 trees, summer · 3 trees, autumn · R new random scene
//        O options sheet · F full screen · ⌘Q quit
//  Lighting of the trees, each key steps through five levels:
//        A ambient daylight · W light from the window · L lamps
//

import AppKit
import ScreenSaver

final class PreviewController: NSObject, NSApplicationDelegate {

    private let saverClass: ScreenSaverView.Type
    private let defaults: UserDefaults?
    private var window: NSWindow!
    private var saver: ScreenSaverView?

    // Lighting levels to step through, and where each control stands (the built-in look is the middle one, and for the window light the first: off)
    private static let ambientLevels: [Double] = [0.55, 0.75, 1.0, 1.3, 1.7]
    private static let windowLevels: [Double] = [0.0, 0.5, 1.0, 1.8, 3.0]
    private static let lampLevels: [Double] = [0.4, 0.7, 1.0, 1.4, 2.0]
    private var ambient = 2, windowLight = 0, lampLight = 2

    init(saverClass: ScreenSaverView.Type, module: String) {
        self.saverClass = saverClass
        self.defaults = ScreenSaverDefaults(forModuleWithName: module)
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 1280, height: 800),
                          styleMask: [.titled, .closable, .miniaturizable, .resizable],
                          backing: .buffered, defer: false)
        defaults?.set(Int.random(in: 1...Int(Int32.max)), forKey: "tuneSeed")
        applyLighting()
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
        add("City street at night", #selector(showStreet), "1")
        add("Trees, summer", #selector(showSummer), "2")
        add("Trees, autumn", #selector(showAutumn), "3")
        scene.addItem(.separator())
        add("New random scene", #selector(newScene), "r")
        add("Options…", #selector(showOptions), "o")
        add("Full screen", #selector(toggleFullScreen), "f")
        scene.addItem(.separator())
        add("Trees: next ambient level", #selector(nextAmbient), "a")
        add("Trees: next window light level", #selector(nextWindowLight), "w")
        add("Trees: next lamp level", #selector(nextLamps), "l")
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

    private func choose(scene: Int, season: Int) {
        defaults?.set(scene, forKey: "scene")
        defaults?.set(season, forKey: "season")
        defaults?.synchronize()
        reload()
    }

    @objc private func showStreet() { choose(scene: 0, season: defaults?.integer(forKey: "season") ?? 0) }
    @objc private func showSummer() { choose(scene: 1, season: 0) }
    @objc private func showAutumn() { choose(scene: 1, season: 1) }
    /// A different scene; the lighting keys then keep it, so that levels can be compared.
    @objc private func newScene() {
        defaults?.set(Int.random(in: 1...Int(Int32.max)), forKey: "tuneSeed")
        defaults?.synchronize()
        reload()
    }

    @objc private func nextAmbient() { ambient = (ambient + 1) % 5; applyLighting(); reload() }
    @objc private func nextWindowLight() { windowLight = (windowLight + 1) % 5; applyLighting(); reload() }
    @objc private func nextLamps() { lampLight = (lampLight + 1) % 5; applyLighting(); reload() }

    private func applyLighting() {
        let a = Self.ambientLevels[ambient], w = Self.windowLevels[windowLight], l = Self.lampLevels[lampLight]
        defaults?.set(a, forKey: "tuneAmbient")
        defaults?.set(w, forKey: "tuneNearLight")
        defaults?.set(l, forKey: "tuneLamps")
        defaults?.synchronize()
        window.title = String(format: "Rain preview  ·  A ambient %.2f (%d/5)  ·  W window light %.1f (%d/5)  ·  L lamps %.1f (%d/5)  ·  1 2 3 scene  R new  O options  F full screen",
                              a, ambient + 1, w, windowLight + 1, l, lampLight + 1)
    }
    @objc private func toggleFullScreen() { window.toggleFullScreen(nil) }

    @objc private func showOptions() {
        guard let saver, saver.hasConfigureSheet, let sheet = saver.configureSheet else { return }
        window.beginSheet(sheet) { _ in }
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
