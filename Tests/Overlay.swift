import AppKit

// Run separately in a logged-in session. Use real panels but mock the
// transfer tables. Keep the texture below one alpha step during this test.
@main @MainActor enum OverlayCheck {
    static func main() {
        let app = NSApplication.shared
        app.setActivationPolicy(.accessory)
        let displays = DisplayArea.current
        precondition(!displays.isEmpty)
        let io = TestTransfer()
        let ramp = (0..<256).map { Float($0) / 255 }
        for area in displays {
            io.values[area.id] = TransferCurve(red: ramp, green: ramp, blue: ramp)
        }
        let original = io.values
        let desktop = Desktop(transfer: io)
        let filter = Filter(intensity: 10, grain: 1, enabled: true)
        let standard = UserDefaults.standard.bool(forKey: "MasaUseStandardOverlay")
        for _ in 0..<3 {
            desktop.apply(filter)
            precondition(desktop.windows.count == displays.count && !desktop.hasOverlayFallback)
            let panels = desktop.windows
            let writes = io.writes
            weak var space = desktop.overlaySpace
            if standard {
                precondition(space == nil)
            } else {
                precondition(space != nil, "Overlay space unavailable on this system")
                precondition(panels.values.allSatisfy { space!.contains($0) })
            }
            var reorders = 0
            for _ in 0..<50 {
                desktop.checkVisibility { _ in reorders += 1 }
            }
            precondition(io.writes == writes)
            if !standard { precondition(reorders == 0) }
            var changed = filter
            changed.intensity = 12
            desktop.apply(changed)
            precondition(panels.allSatisfy { desktop.windows[$0.key] === $0.value })
            precondition(desktop.overlaySpace === space)
            changed.grain = 0
            desktop.apply(changed)
            precondition(desktop.windows.isEmpty && space == nil)
            desktop.apply(filter)
            space = desktop.overlaySpace
            if !standard { precondition(space != nil) }
            desktop.clear()
            precondition(space == nil && desktop.windows.isEmpty && io.values == original)
        }
        let mode = standard ? "standard overlay" : "stationary overlay space"
        print("PASS — \(mode), stable panels, 150 visibility checks, slider edits and cleanup")
    }
}
