import AppKit
import ClipkeepCore
import os

/// The settings window for the look of Clipkeep. Every change applies at once to all windows.
@MainActor
final class AppearanceWindowController: NSObject, NSWindowDelegate {
    private nonisolated static let logger = Logger(
        subsystem: AppInfo.bundleIdentifier, category: "appearance")

    private let window: NSWindow
    private let accentMenu = NSPopUpButton(frame: .zero, pullsDown: false)
    private let textSizeMenu = NSPopUpButton(frame: .zero, pullsDown: false)
    private let densityMenu = NSPopUpButton(frame: .zero, pullsDown: false)
    private let modeMenu = NSPopUpButton(frame: .zero, pullsDown: false)
    private let errorLabel = NSTextField(wrappingLabelWithString: "")

    override init() {
        window = NSWindow(
            contentRect: NSRect(origin: .zero, size: Metrics.Window.settings),
            styleMask: [.titled, .closable], backing: .buffered, defer: true)
        super.init()
        build()
    }

    func show() {
        showCurrentValues()
        errorLabel.stringValue = ""
        if !window.isVisible { window.center() }
        NSApp.activate(ignoringOtherApps: true)
        window.makeKeyAndOrderFront(nil)
    }

    private func build() {
        window.title = "Erscheinungsbild"
        window.isReleasedWhenClosed = false
        window.delegate = self

        fill(accentMenu, AccentColor.allCases.map(\.title))
        fill(textSizeMenu, TextSize.allCases.map(\.title))
        fill(densityMenu, RowDensity.allCases.map(\.title))
        fill(modeMenu, AppearanceMode.allCases.map(\.title))
        for menu in [accentMenu, textSizeMenu, densityMenu, modeMenu] {
            menu.target = self
            menu.action = #selector(valueChanged)
        }

        let reset = NSButton(
            title: "Zurücksetzen", target: self, action: #selector(resetToStandard))
        errorLabel.textColor = .systemRed
        errorLabel.font = Typography.caption

        accentMenu.toolTip = "Die Akzentfarbe färbt die Typ-Symbole in Palette und Historie."
        let grid = NSGridView(views: [
            [NSTextField(labelWithString: "Erscheinungsbild:"), modeMenu],
            [NSTextField(labelWithString: "Akzentfarbe (Typ-Symbole):"), accentMenu],
            [NSTextField(labelWithString: "Schriftgrösse:"), textSizeMenu],
            [NSTextField(labelWithString: "Zeilendichte:"), densityMenu],
        ])
        grid.rowSpacing = Metrics.Space.m
        grid.columnSpacing = Metrics.Space.s
        grid.column(at: 0).xPlacement = .trailing

        let stack = NSStackView(views: [grid, errorLabel, reset])
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = Metrics.Space.l
        stack.edgeInsets = NSEdgeInsets(
            top: Metrics.Space.l, left: Metrics.Space.l, bottom: Metrics.Space.l,
            right: Metrics.Space.l)
        window.contentView = stack
        showCurrentValues()
    }

    private func fill(_ menu: NSPopUpButton, _ titles: [String]) {
        menu.addItems(withTitles: titles)
    }

    private func showCurrentValues() {
        let settings = Theme.settings
        accentMenu.selectItem(at: AccentColor.allCases.firstIndex(of: settings.accent) ?? 0)
        textSizeMenu.selectItem(at: TextSize.allCases.firstIndex(of: settings.textSize) ?? 0)
        densityMenu.selectItem(at: RowDensity.allCases.firstIndex(of: settings.density) ?? 0)
        modeMenu.selectItem(at: AppearanceMode.allCases.firstIndex(of: settings.mode) ?? 0)
    }

    @objc private func valueChanged() {
        let chosen = AppearanceSettings(
            accent: AccentColor.allCases[accentMenu.indexOfSelectedItem],
            textSize: TextSize.allCases[textSizeMenu.indexOfSelectedItem],
            density: RowDensity.allCases[densityMenu.indexOfSelectedItem],
            mode: AppearanceMode.allCases[modeMenu.indexOfSelectedItem])
        save { try Theme.update(chosen) }
    }

    @objc private func resetToStandard() {
        save { try Theme.reset() }
        showCurrentValues()
    }

    private func save(_ change: () throws -> Void) {
        do {
            try change()
            errorLabel.stringValue = ""
        } catch {
            Self.logger.error(
                "Saving the appearance failed: \(String(describing: error), privacy: .public)")
            errorLabel.stringValue = "Die Einstellung konnte nicht gespeichert werden."
        }
    }
}
