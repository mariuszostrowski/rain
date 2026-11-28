//
//  ConfigureSheet.swift
//  rain
//
//  The Options sheet: which scene is behind the glass and, for trees, the season.
//

import AppKit

final class ConfigureSheetController: NSObject {

    let window: NSWindow

    private let scenePopUp = NSPopUpButton()
    private let seasonPopUp = NSPopUpButton()
    private let onChange: () -> Void

    /// `onChange` runs after new settings have been saved.
    init(onChange: @escaping () -> Void) {
        self.onChange = onChange
        window = NSPanel(contentRect: NSRect(x: 0, y: 0, width: 340, height: 140),
                         styleMask: [.titled],
                         backing: .buffered,
                         defer: true)
        window.isReleasedWhenClosed = false
        super.init()

        scenePopUp.addItems(withTitles: SceneKind.allCases.map(\.title))
        scenePopUp.target = self
        scenePopUp.action = #selector(sceneChanged(_:))
        seasonPopUp.addItems(withTitles: Season.allCases.map(\.title))

        let grid = NSGridView(views: [
            [NSTextField(labelWithString: "Scene:"), scenePopUp],
            [NSTextField(labelWithString: "Season:"), seasonPopUp]
        ])
        grid.column(at: 0).xPlacement = .trailing
        grid.rowAlignment = .firstBaseline
        grid.rowSpacing = 10

        let cancel = NSButton(title: "Cancel", target: self, action: #selector(cancel(_:)))
        cancel.keyEquivalent = "\u{1b}"
        let ok = NSButton(title: "OK", target: self, action: #selector(confirm(_:)))
        ok.keyEquivalent = "\r"
        let buttons = NSStackView(views: [cancel, ok])
        buttons.orientation = .horizontal

        let stack = NSStackView(views: [grid, buttons])
        stack.orientation = .vertical
        stack.alignment = .trailing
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
            scenePopUp.widthAnchor.constraint(greaterThanOrEqualToConstant: 200),
            seasonPopUp.widthAnchor.constraint(equalTo: scenePopUp.widthAnchor)
        ])
        window.contentView = content
    }

    /// Shows the stored settings; call before presenting the sheet.
    func reload() {
        let settings = RainSettings.load()
        scenePopUp.selectItem(at: settings.scene.rawValue)
        seasonPopUp.selectItem(at: settings.season.rawValue)
        updateSeasonAvailability()
    }

    private func updateSeasonAvailability() {
        seasonPopUp.isEnabled = scenePopUp.indexOfSelectedItem == SceneKind.trees.rawValue
    }

    @objc private func sceneChanged(_ sender: Any?) {
        updateSeasonAvailability()
    }

    @objc private func confirm(_ sender: Any?) {
        let stored = RainSettings.load()
        var settings = stored
        settings.scene = SceneKind(rawValue: scenePopUp.indexOfSelectedItem) ?? .street
        settings.season = Season(rawValue: seasonPopUp.indexOfSelectedItem) ?? .summer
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
