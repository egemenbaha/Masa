import AppKit

@MainActor final class PaperWindow: NSPanel {
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }
    override func cancelOperation(_ sender: Any?) { orderOut(nil) }
    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        if event.modifierFlags.intersection(.deviceIndependentFlagsMask) == .command {
            if event.charactersIgnoringModifiers == "q" { NSApp.terminate(self); return true }
            if event.charactersIgnoringModifiers == "w" { orderOut(nil); return true }
        }
        return super.performKeyEquivalent(with: event)
    }

    func place(near button: NSStatusBarButton?) {
        // A hidden status window can still report a frame under the camera housing.
        let window = button?.window
        let anchor = window?.occlusionState.contains(.visible) == true ? window?.frame : nil
        let pointerScreen = NSScreen.screens.first { $0.frame.contains(NSEvent.mouseLocation) }
        if let screen = (anchor == nil ? pointerScreen : window?.screen) ?? NSScreen.main {
            let area = screen.visibleFrame
            let safeRight = screen.auxiliaryTopRightArea?.minX ?? area.minX
            let usable = anchor.flatMap { $0.minX >= safeRight && $0.maxX <= area.maxX ? $0 : nil }
            let x = (usable?.midX ?? area.midX) - frame.width/2
            let y = min(usable?.minY ?? area.maxY, area.maxY)
            let top = min(area.maxY, max(y-5, area.minY+frame.height))
            let left = max(area.minX+6, min(area.maxX-frame.width-6, x))
            if frame.minX != left || frame.maxY != top {
                setFrameTopLeftPoint(NSPoint(x: left, y: top))
            }
        } else {
            center()
        }
    }

    func show(near button: NSStatusBarButton?) {
        place(near: button)
        makeKeyAndOrderFront(nil)
    }
}

@MainActor final class App: NSObject, NSApplicationDelegate, NSWindowDelegate {
    private let desktop = Desktop(transfer: QuartzTransfer())
    private var sleeping = false
    private var inactiveSession = false
    private var suspended: Bool { sleeping || inactiveSession }
    private let shortcut = PanelShortcut()
    private var item: NSStatusItem!
    private var controls: FilterPanel!
    private var panel: PaperWindow!
    private var symbols: [NSImage] = []

    func applicationDidFinishLaunching(_ notification: Notification) {
        guard let url = Bundle.main.url(forResource: "Layout", withExtension: "pdf"),
              let sheet = PrintSheet(url: url) else {
            let alert = NSAlert()
            alert.messageText = "Masa couldn’t load the screen filter panel."
            alert.informativeText = "Extract Masa.app from the ZIP file again to restore the layout."
            alert.runModal()
            NSApp.terminate(nil)
            return
        }
        // A first-launch hint for AppKit. A position saved by Command-dragging
        // takes precedence, and macOS ultimately decides which items fit.
        let name = "Masa"
        UserDefaults.standard.register(defaults: ["NSStatusItem Preferred Position " + name: 350])
        item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        item.autosaveName = NSStatusItem.AutosaveName(name)
        item.isVisible = true
        symbols = [sheet.glyph(enabled: false), sheet.glyph(enabled: true)]
        if let button = item.button {
            button.image = symbols[0]
            button.target = self
            button.action = #selector(iconTapped(_:))
            button.sendAction(on: [.leftMouseUp, .rightMouseUp])
            button.setAccessibilityLabel("Masa screen filter")
        }
        controls = FilterPanel(sheet: sheet)
        panel = PaperWindow(contentRect: controls.bounds, styleMask: [.borderless, .nonactivatingPanel],
                            backing: .buffered, defer: false)
        panel.isFloatingPanel = true
        panel.isReleasedWhenClosed = false
        panel.isRestorable = false
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.title = "Masa — Screen Filter"
        panel.hasShadow = true
        panel.hidesOnDeactivate = false
        panel.level = NSWindow.Level(rawValue: Veil.overlayLevel.rawValue + 1)
        panel.collectionBehavior = [.canJoinAllApplications, .canJoinAllSpaces, .transient,
                                    .fullScreenAuxiliary, .ignoresCycle]
        panel.contentView = controls
        panel.delegate = self
        shortcut.onPress = { [weak self] in self?.togglePanel() }
        shortcut.start()
        controls.setShortcut(shortcut.keys)
        controls.quit = { NSApp.terminate(nil) }
        controls.changed = { [weak self] filter in self?.update(filter) }
        update(controls.settings)
        let center = NSWorkspace.shared.notificationCenter
        for name in [NSWorkspace.willSleepNotification, NSWorkspace.didWakeNotification,
                     NSWorkspace.sessionDidResignActiveNotification, NSWorkspace.sessionDidBecomeActiveNotification] {
            center.addObserver(self, selector: #selector(sessionChanged(_:)), name: name, object: nil)
        }
        for name in [NSWorkspace.didActivateApplicationNotification, NSWorkspace.activeSpaceDidChangeNotification] {
            center.addObserver(self, selector: #selector(switched(_:)), name: name, object: nil)
        }
        panel.show(near: item.button)
    }

    @objc private func iconTapped(_ sender: NSStatusBarButton) {
        if NSApp.currentEvent?.type == .rightMouseUp ||
            NSApp.currentEvent?.modifierFlags.contains(.control) == true {
            controls.toggle()
        } else {
            togglePanel()
        }
    }

    private func togglePanel() {
        guard !suspended else { return }
        if panel.isVisible && panel.isOnActiveSpace {
            panel.orderOut(nil)
        } else {
            panel.show(near: item.button)
        }
    }

    private func update(_ filter: Filter) {
        if !suspended { desktop.apply(filter) }
        reflectDisplayState()
    }
    private func reflectDisplayState() {
        guard let controls, let panel else { return }
        let filter = controls.settings
        controls.previewUsesDisplayTone = desktop.usesDisplayTone(panel.screen)
        item.button?.image = symbols[filter.enabled ? 1 : 0]
        let name = filter.enabled ? filter.tint.title + " \(filter.intensity)%" : "Off"
        let mode = desktop.hasOverlayFallback ? " · Overlay fallback" : ""
        let keys = shortcut.keys.map { " · Panel " + $0 } ?? ""
        item.button?.toolTip = "Masa · \(name)\(mode)\(keys) — Right-click to turn the filter on or off"
    }
    func windowDidChangeScreen(_ notification: Notification) { reflectDisplayState() }
    func windowDidResignKey(_ notification: Notification) { panel?.orderOut(nil) }
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        panel?.show(near: item?.button)
        return true
    }
    @objc private func sessionChanged(_ notification: Notification) {
        switch notification.name {
        case NSWorkspace.willSleepNotification: sleeping = true
        case NSWorkspace.didWakeNotification: sleeping = false
        case NSWorkspace.sessionDidResignActiveNotification: inactiveSession = true
        case NSWorkspace.sessionDidBecomeActiveNotification: inactiveSession = false
        default: return
        }
        if suspended { desktop.clear() } else { resync() }
    }
    @objc private func switched(_ notification: Notification) {
        // No app identifiers or window contents are read or retained.
        guard !suspended else { return }
        desktop.checkVisibility()
        reflectDisplayState()
    }
    func applicationDidChangeScreenParameters(_ notification: Notification) { resync() }
    private func resync() {
        guard let controls, !suspended else { return }
        desktop.apply(controls.settings)
        desktop.checkVisibility()
        if panel.isVisible { panel.place(near: item.button) }
        reflectDisplayState()
    }
    func applicationWillTerminate(_ notification: Notification) {
        NSWorkspace.shared.notificationCenter.removeObserver(self)
        shortcut.stop()
        desktop.clear()
    }
    func applicationShouldSaveApplicationState(_ app: NSApplication) -> Bool { false }
    func applicationShouldRestoreApplicationState(_ app: NSApplication) -> Bool { false }
}

@main @MainActor enum Masa {
    static func main() {
        let app = NSApplication.shared
        let delegate = App()
        app.setActivationPolicy(.accessory)
        app.delegate = delegate
        withExtendedLifetime(delegate) { app.run() }
    }
}
