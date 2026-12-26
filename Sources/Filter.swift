import AppKit

enum Tint: Int, CaseIterable {
    case paper, amber, dim
    var title: String { ["Paper", "Amber", "Dim"][rawValue] }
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

    // Two black and two white dots per 8 × 8 block, in a fixed random
    // order. If macOS masks the texture window, its contribution to a flat
    // field changes by at most 0.115 / 32 before display calibration.
    static let speckles: CGImage = {
        let side = 192
        var state: UInt64 = 711
        var rgba = [UInt8](repeating: 0, count: side * side * 4)
        for y in stride(from: 0, to: side, by: 8) {
            for x in stride(from: 0, to: side, by: 8) {
                var positions = Array(0..<64)
                for k in 0..<4 {
                    state = state &* 6364136223846793005 &+ 1442695040888963407
                    positions.swapAt(k, k + Int(state >> 32) % (64 - k))
                    let i = positions[k]
                    let offset = ((y + i / 8) * side + x + i % 8) * 4
                    let value: UInt8 = k < 2 ? 0 : 255
                    for c in 0..<3 { rgba[offset + c] = value }
                    rgba[offset + 3] = 255
                }
            }
        }
        return CGImage(width: side, height: side, bitsPerComponent: 8, bitsPerPixel: 32,
            bytesPerRow: 4 * side, space: CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedLast.rawValue),
            provider: CGDataProvider(data: Data(rgba) as CFData)!, decode: nil,
            shouldInterpolate: false, intent: .defaultIntent)!
    }()

    func draw(over rect: CGRect, in context: CGContext, textureOnly: Bool = false) {
        guard amount > 0 else { return }
        context.saveGState()
        defer { context.restoreGState() }
        context.clip(to: rect)
        let (r, g, b, a) = tint.rgba
        if !textureOnly {
            context.setFillColor(CGColor(srgbRed: r, green: g, blue: b, alpha: a * amount))
            context.fill(rect)
        }
        if grainOpacity > 0 {
            let tile = textureOnly ? Self.speckles : Self.tile
            let gain = (1 - a * amount) * (1 - grainOpacity)
            context.setAlpha(textureOnly ? grainOpacity / gain : grainOpacity)
            context.interpolationQuality = .none
            let side = CGFloat(tile.width) / max(1, abs(context.ctm.a))
            context.draw(tile, in: CGRect(x: 0, y: 0, width: side, height: side), byTiling: true)
        }
    }
}

@MainActor final class VeilView: NSView {
    var filter = Filter() { didSet { if oldValue != filter { needsDisplay = true } } }
    var textureOnly = false { didSet { if oldValue != textureOnly { needsDisplay = true } } }
    override var isOpaque: Bool { false }
    override func draw(_ dirty: NSRect) {
        guard let ctx = NSGraphicsContext.current?.cgContext else { return }
        ctx.clear(dirty)
        if filter.visible { filter.draw(over: bounds, in: ctx, textureOnly: textureOnly) }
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

/// Each display can independently use output color or the overlay fallback.
@MainActor final class Desktop {
    private(set) var windows: [CGDirectDisplayID: Veil] = [:]
    private(set) var overlaySpace: OverlaySpace?
    private let tone: DisplayTone
    private var displays: [DisplayArea] = []
    private var settings = Filter()
    init(transfer: TransferIO) { tone = DisplayTone(io: transfer) }

    func usesDisplayTone(_ screen: NSScreen?) -> Bool {
        guard let id = screen?.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber else { return false }
        return settings.visible && tone.isActive(id.uint32Value)
    }

    var hasOverlayFallback: Bool { windows.values.contains { !$0.surface.textureOnly } }

    func clear() {
        settings.enabled = false
        displays.removeAll()
        tone.release()
        for w in windows.values { w.close() }
        windows.removeAll()
        overlaySpace = nil
    }

    func apply(_ filter: Filter) {
        reconcile(filter, displays: DisplayArea.current, present: show)
    }

    private func show(_ window: Veil) {
        window.displayIfNeeded()
        window.orderFrontRegardless()
        if overlaySpace == nil { overlaySpace = OverlaySpace() }
        overlaySpace?.include(window)
    }

    // Both app activation and a completed Space switch can leave a panel unordered.
    // Never hide, resize or repaint a healthy window when focus changes.
    func checkVisibility(present: ((Veil) -> Void)? = nil) {
        let showWindow = present ?? show
        if displays.contains(where: { tone.changed($0.id) }) {
            reconcile(settings, displays: displays, present: showWindow)
        }
        for w in windows.values {
            // An independent overlay can report isOnActiveSpace == false
            // while fully visible. Reordering it would interrupt a swipe.
            if w.isVisible && overlaySpace?.include(w) == true { continue }
            if !w.isVisible || !w.isOnActiveSpace { showWindow(w) }
        }
    }

    func reconcile(_ filter: Filter, displays: [DisplayArea], present: (Veil) -> Void) {
        if !filter.visible { clear(); return }

        // A transient empty screen list can occur mid-reconfiguration. Keep the last
        // good frame until the replacement display list arrives.
        let valid = displays.filter { !$0.frame.isEmpty }
        guard !valid.isEmpty else { return }
        self.displays = valid
        settings = filter
        let connected = Set(valid.map(\.id))
        tone.release(except: connected)
        var old = windows
        var next: [CGDirectDisplayID: Veil] = [:]
        var newWindows: [Veil] = []
        var visited: Set<CGDirectDisplayID> = []
        for display in valid where visited.insert(display.id).inserted {
            let textureOnly = tone.apply(filter, to: display.id)
            if textureOnly && filter.grainOpacity == 0 { continue }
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
            window.surface.textureOnly = textureOnly
            window.configure(filter, frame: display.frame)
            next[display.id] = window
        }
        windows = next
        for window in newWindows { present(window) }
        for removed in old.values { removed.close() }
        if windows.isEmpty { overlaySpace = nil }
    }
}
