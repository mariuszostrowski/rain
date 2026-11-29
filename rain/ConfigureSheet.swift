//
//  ConfigureSheet.swift
//  rain
//
//  The Options sheet: which scene is behind the glass and, for the trees,
//  the season, the lighting and how many trees there are.
//

import AppKit

final class ConfigureSheetController: NSObject {

    let window: NSWindow

    private let scenePopUp = NSPopUpButton()
    private let seasonPopUp = NSPopUpButton()
    private let daylight = ConfigureSheetController.slider(RainSettings.daylightRange)
    private let lamps = ConfigureSheetController.slider(RainSettings.lampsRange)
    private let windowLight = ConfigureSheetController.slider(RainSettings.windowLightRange)
    private let density = ConfigureSheetController.slider(RainSettings.densityRange)
    private let restore = NSButton()
    private let onChange: () -> Void

    private static func slider(_ range: ClosedRange<Float>) -> NSSlider {
        NSSlider(value: Double(range.lowerBound), minValue: Double(range.lowerBound),
                 maxValue: Double(range.upperBound), target: nil, action: nil)
    }

    /// `onChange` runs after new settings have been saved.
    init(onChange: @escaping () -> Void) {
        self.onChange = onChange
        window = NSPanel(contentRect: NSRect(x: 0, y: 0, width: 380, height: 300),
                         styleMask: [.titled],
                         backing: .buffered,
                         defer: true)
        window.isReleasedWhenClosed = false
        super.init()

        scenePopUp.addItems(withTitles: SceneKind.allCases.map(\.title))
        scenePopUp.target = self
        scenePopUp.action = #selector(sceneChanged(_:))
        seasonPopUp.addItems(withTitles: Season.allCases.map(\.title))

        func row(_ title: String, _ control: NSView) -> [NSView] {
            [NSTextField(labelWithString: title), control]
        }
        let grid = NSGridView(views: [
            row("Scene:", scenePopUp),
            row("Season:", seasonPopUp),
            row("Daylight:", daylight),
            row("Lamps:", lamps),
            row("Window light:", windowLight),
            row("Trees:", density)
        ])
        grid.column(at: 0).xPlacement = .trailing
        grid.rowAlignment = .firstBaseline
        grid.rowSpacing = 10
        grid.row(at: 2).topPadding = 8      // the sliders belong to the trees

        restore.title = "Restore Defaults"
        restore.bezelStyle = .rounded
        restore.target = self
        restore.action = #selector(restoreDefaults(_:))
        let cancel = NSButton(title: "Cancel", target: self, action: #selector(cancel(_:)))
        cancel.keyEquivalent = "\u{1b}"
        let ok = NSButton(title: "OK", target: self, action: #selector(confirm(_:)))
        ok.keyEquivalent = "\r"
        let spacer = NSView()
        spacer.setContentHuggingPriority(.defaultLow, for: .horizontal)
        let buttons = NSStackView(views: [restore, spacer, cancel, ok])
        buttons.orientation = .horizontal

        let stack = NSStackView(views: [grid, buttons])
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = 18
        stack.edgeInsets = NSEdgeInsets(top: 20, left: 20, bottom: 20, right: 20)
        stack.translatesAutoresizingMaskIntoConstraints = false

        let content = NSView()
        content.addSubview(stack)
        NSLayoutConstraint.activate([
            stack.leadingAnchor.constraint(equalTo: content.leadingAnchor),
            stack.trailingAnchor.constraint(equalTo: content.trailingAnchor),
            stack.topAnchor.constraint(equalTo: content.topAnchor),
            stack.bottomAnchor.constraint(equalTo: content.bottomAnchor),
            buttons.widthAnchor.constraint(equalTo: grid.widthAnchor),
            scenePopUp.widthAnchor.constraint(greaterThanOrEqualToConstant: 220),
            seasonPopUp.widthAnchor.constraint(equalTo: scenePopUp.widthAnchor),
            daylight.widthAnchor.constraint(equalTo: scenePopUp.widthAnchor),
            lamps.widthAnchor.constraint(equalTo: scenePopUp.widthAnchor),
            windowLight.widthAnchor.constraint(equalTo: scenePopUp.widthAnchor),
            density.widthAnchor.constraint(equalTo: scenePopUp.widthAnchor)
        ])
        window.contentView = content
        window.setContentSize(content.fittingSize)
    }

    /// Shows the stored settings; call before presenting the sheet.
    func reload() {
        show(RainSettings.load())
    }

    private func show(_ settings: RainSettings) {
        scenePopUp.selectItem(at: settings.scene.rawValue)
        seasonPopUp.selectItem(at: settings.season.rawValue)
        daylight.floatValue = settings.daylight
        lamps.floatValue = settings.lamps
        windowLight.floatValue = settings.windowLight
        density.floatValue = settings.density
        updateAvailability()
    }

    /// Everything but the scene itself only applies to the trees.
    private func updateAvailability() {
        let trees = scenePopUp.indexOfSelectedItem == SceneKind.trees.rawValue
        for control in [seasonPopUp, daylight, lamps, windowLight, density, restore] as [NSControl] {
            control.isEnabled = trees
        }
    }

    @objc private func sceneChanged(_ sender: Any?) {
        updateAvailability()
    }

    /// Puts the sliders back; scene and season stay as chosen.
    @objc private func restoreDefaults(_ sender: Any?) {
        var settings = RainSettings()
        settings.scene = SceneKind(rawValue: scenePopUp.indexOfSelectedItem) ?? .street
        settings.season = Season(rawValue: seasonPopUp.indexOfSelectedItem) ?? .summer
        show(settings)
    }

    @objc private func confirm(_ sender: Any?) {
        let stored = RainSettings.load()
        var settings = stored
        settings.scene = SceneKind(rawValue: scenePopUp.indexOfSelectedItem) ?? .street
        settings.season = Season(rawValue: seasonPopUp.indexOfSelectedItem) ?? .summer
        settings.daylight = daylight.floatValue
        settings.lamps = lamps.floatValue
        settings.windowLight = windowLight.floatValue
        settings.density = density.floatValue
        let changed = settings != stored
        settings.save()
        dismiss()
        if changed { onChange() }
    }

    @objc private func cancel(_ sender: Any?) {
        dismiss()
    }

    /// System Settings shows the sheet from another process and must be told that it
    /// has ended. Depending on the macOS version the window has a sheet parent or was
    /// started through the old application-modal API.
    private func dismiss() {
        if let parent = window.sheetParent {
            parent.endSheet(window)
        } else {
            NSApp.endSheet(window)
        }
        window.orderOut(nil)
    }
}
