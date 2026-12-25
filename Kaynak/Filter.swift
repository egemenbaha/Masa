import AppKit

enum Tint: Int, CaseIterable {
    case paper, amber, dim
    var title: String { ["Kâğıt", "Kehribar", "Loş"][rawValue] }
    // At full strength the darkest choice still preserves the desktop.
    var rgba: (CGFloat, CGFloat, CGFloat, CGFloat) {
        switch self {
        case .paper: return (0.66, 0.48, 0.16, 0.255)
        case .amber: return (0.79, 0.39, 0.045, 0.40)
        case .dim:   return (0.024, 0.033, 0.055, 0.56)
        }
    }
}

struct Filter: Equatable {
    var tint: Tint = .paper
    var intensity: Int = 65
    var grain: Int = 25
    var enabled = false
    var amount: CGFloat { min(1, max(0, CGFloat(intensity) / 100)) }
    var grainOpacity: CGFloat { min(1, max(0, CGFloat(grain) / 100)) * amount * 0.115 }
    var visible: Bool { enabled && amount > 0 }

    // One static tile at screen resolution. No animation, sampling, or recording.
    private static let tile: CGImage = {
        let n = 192
        var seed: UInt64 = 711
        let bytes = (0..<(n*n)).map { _ -> UInt8 in
            seed = seed &* 6364136223846793005 &+ 1442695040888963407
            return UInt8(truncatingIfNeeded: seed >> 56)
        }
        let provider = CGDataProvider(data: Data(bytes) as CFData)!
        return CGImage(width: n, height: n, bitsPerComponent: 8, bitsPerPixel: 8,
            bytesPerRow: n, space: CGColorSpaceCreateDeviceGray(), bitmapInfo: [],
            provider: provider, decode: nil, shouldInterpolate: false, intent: .defaultIntent)!
    }()

    func draw(over rect: CGRect, in context: CGContext) {
        guard amount > 0 else { return }
        context.saveGState()
        defer { context.restoreGState() }
        context.clip(to: rect)
        let (r, g, b, a) = tint.rgba
        context.setFillColor(CGColor(srgbRed: r, green: g, blue: b, alpha: a * amount))
        context.fill(rect)
        if grainOpacity > 0 {
            context.setAlpha(grainOpacity)
            context.interpolationQuality = .none
            let side = CGFloat(Self.tile.width) / max(1, abs(context.ctm.a))
            context.draw(Self.tile, in: CGRect(x: 0, y: 0, width: side, height: side), byTiling: true)
        }
    }
}

@MainActor final class VeilView: NSView {
    var filter = Filter() { didSet { if oldValue != filter { needsDisplay = true } } }
    override var isOpaque: Bool { false }
    override func draw(_ dirty: NSRect) {
        guard let ctx = NSGraphicsContext.current?.cgContext else { return }
        ctx.clear(dirty)
        if filter.visible { filter.draw(over: bounds, in: ctx) }
    }
    override func hitTest(_ point: NSPoint) -> NSView? { nil }
    override func viewDidChangeBackingProperties() { super.viewDidChangeBackingProperties(); needsDisplay = true }
}

/// The filter is independent of the key app and of the menu-bar controls.
@MainActor final class Veil: NSPanel {
    static var overlayLevel: NSWindow.Level {
        NSWindow.Level(rawValue: Int(CGWindowLevelForKey(.overlayWindow)))
    }
    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }
    override func constrainFrameRect(_ frameRect: NSRect, to screen: NSScreen?) -> NSRect { frameRect }
    let surface = VeilView(frame: .zero)

    init(covering area: NSRect) {
        super.init(contentRect: area, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered,
                   defer: false)
        isFloatingPanel = true
        hidesOnDeactivate = false
        canHide = false
        isMovable = false
        isReleasedWhenClosed = false
        isRestorable = false
        hasShadow = false
        backgroundColor = .clear
        isOpaque = false
        isExcludedFromWindowsMenu = true
        ignoresMouseEvents = true
        animationBehavior = .none
        level = Self.overlayLevel
        collectionBehavior = [.canJoinAllApplications, .canJoinAllSpaces, .stationary,
                              .fullScreenAuxiliary, .ignoresCycle]
        surface.wantsLayer = true
        surface.layerContentsRedrawPolicy = .onSetNeedsDisplay
        contentView = surface
        setFrame(area, display: false)
        setAccessibilityElement(false)
    }

    func configure(_ filter: Filter, frame area: NSRect) {
        if frame != area {
            setFrame(area, display: false, animate: false)
            surface.needsDisplay = true
        }
        surface.filter = filter
    }
}

struct DisplayArea: Equatable {
    let id: CGDirectDisplayID
    let frame: NSRect

    @MainActor static var current: [DisplayArea] {
        NSScreen.screens.enumerated().map { index, screen in
            let number = screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber
            return DisplayArea(id: number?.uint32Value ?? UInt32.max - UInt32(index), frame: screen.frame)
        }
    }
}

/// Windows belong to this process. No changes to display profiles, gamma or system preferences.
@MainActor final class Desktop {
    private(set) var windows: [CGDirectDisplayID: Veil] = [:]
    func clear() {
        for w in windows.values { w.close() }
        windows.removeAll()
    }

    func apply(_ filter: Filter) {
        reconcile(filter, displays: DisplayArea.current) { window in
            window.displayIfNeeded()
            window.orderFrontRegardless()
        }
    }

    // Both app activation and a completed Space switch can leave a panel unordered.
    // Never hide, resize or repaint a healthy window when focus changes.
    func checkVisibility() {
        for w in windows.values where !w.isVisible || !w.isOnActiveSpace {
            w.orderFrontRegardless()
        }
    }

    func reconcile(_ filter: Filter, displays: [DisplayArea], present: (Veil) -> Void) {
        if !filter.visible { clear(); return }

        // A transient empty screen list can occur mid-reconfiguration. Keep the last
        // good frame until the replacement display list arrives.
        let valid = displays.filter { !$0.frame.isEmpty }
        guard !valid.isEmpty else {
            for w in windows.values { w.surface.filter = filter }
            return
        }
        let connected = Set(valid.map(\.id))
        var old = windows
        var next: [CGDirectDisplayID: Veil] = [:]
        var newWindows: [Veil] = []
        for display in valid where next[display.id] == nil {
            let window: Veil
            if let current = old.removeValue(forKey: display.id) {
                window = current
            } else if let match = old.first(where: { !connected.contains($0.key) && $0.value.frame == display.frame }) {
                // Reconnecting monitors can get new IDs but retain the same coverage.
                window = match.value
                old.removeValue(forKey: match.key)
            } else {
                window = Veil(covering: display.frame)
                newWindows.append(window)
            }
            window.configure(filter, frame: display.frame)
            next[display.id] = window
        }
        windows = next
        for window in newWindows { present(window) }
        for removed in old.values { removed.close() }
    }
}
