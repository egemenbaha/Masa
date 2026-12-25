import AppKit

// Local, offline rendering. Tests never turn on the desktop overlay.
@main @MainActor struct Check {
    static func main() throws {
        _ = NSApplication.shared
        let url = URL(fileURLWithPath: CommandLine.arguments[1])
        let folder = URL(fileURLWithPath: CommandLine.arguments[2], isDirectory: true)
        let sheet = PrintSheet(url: url)!
        let panel = FilterPanel(sheet: sheet)
        let window = NSWindow(contentRect: panel.bounds, styleMask: [.borderless], backing: .buffered, defer: false)
        window.isOpaque = false
        window.backgroundColor = .clear
        window.contentView = panel
        var changes: [Filter] = []
        panel.changed = { changes.append($0) }
        func render(_ name: String) throws -> Data {
            let size = panel.bounds.size
            let bitmap = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(size.width)*2,
                pixelsHigh: Int(size.height)*2, bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true,
                isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
            bitmap.size = size
            window.displayIfNeeded()
            panel.layoutSubtreeIfNeeded()
            panel.cacheDisplay(in: panel.bounds, to: bitmap)
            let bytes = bitmap.representation(using: .png, properties: [:])!
            try bytes.write(to: folder.appendingPathComponent(name + ".png"))
            return bytes
        }
        precondition(panel.settings == Filter())
        precondition(Tint.allCases.map(\.title) == ["Paper", "Amber", "Dim"])
        precondition(panel.strength.accessibilityLabel() == "Intensity")
        precondition(panel.texture.accessibilityLabel() == "Grain")
        precondition(panel.exit.accessibilityLabel() == "Quit Masa")
        precondition(panel.power.accessibilityLabel() == "Turn Filter On")
        let paper = try render("Masa")
        for tone in Tint.allCases {
            panel.picks[tone.rawValue].performClick(nil)
            precondition(panel.settings.tint == tone && !panel.settings.enabled)
            for (index, button) in panel.picks.enumerated() {
                let expected = Tint.allCases[index].title + (index == tone.rawValue ? ", selected" : "")
                precondition(button.accessibilityLabel() == expected)
            }
        }
        let dim = try render("Dim")
        panel.picks[1].performClick(nil)
        let amber = try render("Amber")
        precondition(paper != amber && paper != dim && amber != dim)
        panel.power.performClick(nil)
        precondition(panel.settings.visible)
        precondition(panel.power.accessibilityLabel() == "Turn Filter Off")
        _ = try render("Enabled")
        for (slider, n) in [(panel.strength, 88), (panel.texture, 11)] {
            slider.doubleValue = Double(n)
            slider.sendAction(slider.action, to: slider.target)
        }
        precondition(panel.settings.intensity == 88 && panel.settings.grain == 11)
        panel.power.performClick(nil)
        precondition(!panel.settings.enabled)
        precondition(panel.power.accessibilityLabel() == "Turn Filter On")
        print("PASS — English preset, slider, toggle and quit labels")
        _ = try render("Changed")
        for level in [0, 25, 50, 75, 100] {
            panel.strength.doubleValue = Double(level)
            panel.strength.sendAction(panel.strength.action, to: panel.strength.target)
            precondition(panel.settings.intensity == level)
        }
        precondition(changes.last == panel.settings)
        let initial = FilterPanel(sheet: sheet)
        precondition(initial.settings == Filter())
        let desktop = Desktop(transfer: TestTransfer())
        checkTransitions()
        let a = DisplayArea(id: 1, frame: NSRect(x: 0, y: 0, width: 1440, height: 900))
        let b = DisplayArea(id: 2, frame: NSRect(x: -1920, y: 0, width: 1920, height: 1080))
        let displays = [a, b]
        let testFilter = Filter(enabled: true)
        var creations = 0
        func sync(_ screens: [DisplayArea], _ f: Filter = Filter(enabled: true)) {
            desktop.reconcile(f, displays: screens) { _ in creations += 1 }
        }
        sync(displays)
        precondition(desktop.windows.count == displays.count && creations == 2)
        for screen in displays {
            let veil = desktop.windows[screen.id]!
            precondition(!veil.isVisible && veil.ignoresMouseEvents && !veil.canBecomeKey)
            precondition(veil.frame == screen.frame && veil.surface.hitTest(.zero) == nil)
            precondition(veil.surface.frame.size == screen.frame.size)
            precondition(veil.collectionBehavior.contains([.fullScreenAuxiliary, .canJoinAllSpaces,
                                                          .stationary, .canJoinAllApplications, .ignoresCycle]))
            precondition(veil.styleMask.contains(.nonactivatingPanel))
            precondition(!veil.hidesOnDeactivate && !veil.canHide && !veil.canBecomeMain)
            precondition(veil.level == Veil.overlayLevel && veil.surface.wantsLayer)
            precondition(veil.animationBehavior == .none)
        }
        let originalA = desktop.windows[1]!, originalB = desktop.windows[2]!
        let backing = originalA.surface.layer
        for n in 0..<1000 {
            sync(n.isMultiple(of: 2) ? [a,b] : [b,a], testFilter)
            if n.isMultiple(of: 3) { sync([]) }
            precondition(originalA === desktop.windows[1] && originalB === desktop.windows[2])
            precondition(backing === originalA.surface.layer && backing != nil)
        }
        precondition(creations == 2)
        print("PASS — 1,000 repeated/reordered display lists plus 334 empty snapshots, 0 window replacements")
        sync(displays, Filter(tint: .dim, enabled: true))
        precondition(desktop.windows.values.allSatisfy { $0.surface.filter.tint == .dim })
        let newA = DisplayArea(id: 1, frame: NSRect(x: 0, y: 0, width: 1512, height: 982))
        sync([newA,b])
        precondition(desktop.windows[1] === originalA && originalA.frame == newA.frame)
        precondition(originalA.surface.frame.size == newA.frame.size)
        sync([newA])
        precondition(desktop.windows.count == 1 && desktop.windows[1] === originalA)
        sync([DisplayArea(id: 3, frame: newA.frame)])
        precondition(desktop.windows[3] === originalA && creations == 2)
        sync([newA,b])
        precondition(desktop.windows[1] === originalA && creations == 3)
        print("PASS — resize, display detachment, ID remapping and reattachment")
        desktop.apply(Filter())
        precondition(desktop.windows.isEmpty)
        sync(displays, Filter(intensity: 0, enabled: true))
        precondition(desktop.windows.isEmpty && creations == 3)
        for tint in Tint.allCases {
            for grain in [0, 25, 100] {
                let f = Filter(tint: tint, intensity: 100, grain: grain, enabled: true)
                precondition(f.grainOpacity <= 0.115 && f.visible)
            }
        }
        print("PASS — preview, presets, switch, sliders, launch defaults, two simulated screens, refresh and removal")
    }
}
