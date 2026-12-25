import AppKit

/// No access to live screens. A missing key models an unsupported display.
final class TestTransfer: TransferIO {
    var values: [CGDirectDisplayID: TransferCurve] = [:]
    var writes = 0
    var readFailures = 0
    var writeFailures = 0
    var ignoreWrites = false
    func read(_ id: CGDirectDisplayID) -> TransferCurve? {
        if readFailures > 0 { readFailures -= 1; return nil }
        return values[id]
    }
    func write(_ curve: TransferCurve, to id: CGDirectDisplayID) -> Bool {
        writes += 1
        if writeFailures > 0 { writeFailures -= 1; return false }
        if !ignoreWrites { values[id] = curve }
        return true
    }
}

private func ramp(_ n: Int, calibrated: Bool = false) -> TransferCurve {
    let v = (0..<n).map { Float($0) / Float(n - 1) }
    if calibrated {
        return TransferCurve(red: v.map { $0 * $0 }, green: v.map { $0 * 0.91 }, blue: v)!
    }
    return TransferCurve(red: v, green: v, blue: v)!
}

@MainActor private func checkTexture(_ f: Filter) {
    // Drop the window entirely. The solid color is still in the display LUT.
    // Even at maximum grain a flat field's mean should move by < 1 / 255.
    let side = Filter.speckles.width
    let ctx = CGContext(data: nil, width: side, height: side, bitsPerComponent: 8,
                        bytesPerRow: 4 * side, space: CGColorSpaceCreateDeviceRGB(),
                        bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
    let rect = CGRect(x: 0, y: 0, width: side, height: side)
    ctx.clear(rect)
    f.draw(over: rect, in: ctx, textureOnly: true)
    let bytes = ctx.data!.assumingMemoryBound(to: UInt8.self)
    let gain = (1 - f.amount * f.tint.rgba.3) * (1 - f.grainOpacity)
    var occupied = 0, black = 0, white = 0
    for i in 0..<(side * side) {
        let alpha = Int(bytes[i * 4 + 3]), gray = Int(bytes[i * 4])
        if alpha > 0 { occupied += 1 }
        black += gray
        white += alpha - gray
    }
    // Sub-LSB opacity rounds to transparent at very low intensity.
    let alpha = (255 * f.grainOpacity / gain).rounded()
    precondition(occupied == (alpha == 0 ? 0 : side * side / 16),
                 "Unexpected grain coverage: \(occupied) for \(f) at alpha \(alpha)")
    precondition(gain * CGFloat(max(black, white)) / CGFloat(side * side) < 1)
}

@MainActor func checkTransitions() {
    let original = ramp(1024)
    let other = ramp(256, calibrated: true)
    let left = DisplayArea(id: 1, frame: NSRect(x: 0, y: 0, width: 1440, height: 900))
    let right = DisplayArea(id: 2, frame: NSRect(x: 1440, y: 0, width: 1280, height: 720))
    let active = Filter(tint: .dim, intensity: 66, grain: 100, enabled: true)
    let io = TestTransfer()
    io.values = [1: original, 2: other]
    let desktop = Desktop(transfer: io)
    func apply(_ filter: Filter, _ screens: [DisplayArea] = [left, right]) {
        desktop.reconcile(filter, displays: screens) { _ in }
    }
    func switchApp() { desktop.checkVisibility(present: { _ in }) }
    apply(active)
    let expected = io.values
    precondition(expected[1] == original.applying(active) && expected[2] == other.applying(active))
    precondition(expected[1]!.red.last! < 0.65 && expected[1]!.red.last! > 0.62)
    precondition(desktop.windows.count == 2 && !desktop.hasOverlayFallback)
    let first = desktop.windows[1]!
    // Offscreen windows never appear. Model complete compositor occlusion on
    // both activation and Space changes, including transient display updates.
    for i in 0..<1000 {
        switchApp()
        apply(active, i.isMultiple(of: 3) ? [] : [right, left])
        switchApp()
        precondition(io.values == expected && first === desktop.windows[1] && first.surface.textureOnly)
    }
    precondition(io.writes == 2)
    print("PASS — 2,000 focus/Space checks with obscured windows, no output changes or rewrites")

    io.values[1] = original
    switchApp()
    precondition(io.values == expected && io.writes == 3)
    let smooth = Filter(tint: .dim, intensity: 66, grain: 0, enabled: true)
    apply(smooth)
    precondition(desktop.windows.isEmpty && io.values[1] == original.applying(smooth))
    switchApp()
    apply(active)
    precondition(io.values == expected)
    apply(active, [left])
    precondition(io.values[2] == other)
    apply(active)
    precondition(io.values == expected)

    for tint in Tint.allCases {
        for intensity in [1, 25, 66, 100] {
            for grain in [0, 25, 100] {
                let f = Filter(tint: tint, intensity: intensity, grain: grain, enabled: true)
                checkTexture(f)
                apply(f)
                precondition(io.values[1] == original.applying(f))
                precondition(io.values[2] == other.applying(f))
            }
        }
    }
    apply(active)
    precondition(io.values == expected)
    apply(Filter(intensity: 0, enabled: true))
    precondition(io.values == [1: original, 2: other] && desktop.windows.isEmpty)
    print("PASS — all presets, sparse grain, zero-window mode, no compounding, exact calibrated restore")

    io.values[2] = nil
    apply(active)
    precondition(desktop.hasOverlayFallback && desktop.windows[1]!.surface.textureOnly)
    precondition(!desktop.windows[2]!.surface.textureOnly && io.values[1] == expected[1])
    io.readFailures = 1
    apply(active)
    precondition(desktop.windows[1]!.surface.textureOnly)
    io.writeFailures = 1
    desktop.clear()
    precondition(io.values[1] == original)
    io.ignoreWrites = true
    apply(active)
    precondition(desktop.hasOverlayFallback && !desktop.windows[1]!.surface.textureOnly)
    io.ignoreWrites = false
    desktop.clear()
    io.writeFailures = 1
    apply(active, [left])
    precondition(desktop.hasOverlayFallback && io.values[1] == original)
    desktop.clear()
    apply(active, [left])
    io.values[1] = other
    let before = io.writes
    switchApp()
    precondition(desktop.hasOverlayFallback && !desktop.windows[1]!.surface.textureOnly)
    desktop.clear()
    precondition(io.values[1] == other && io.writes == before)
    precondition(TransferCurve(red: [.nan,1], green: [0,1], blue: [0,1]) == nil)
    precondition(TransferCurve(red: [0,1], green: [0,1], blue: [0,0]) == nil)
    print("PASS — mixed displays, transient errors, ignored writes, lost ownership, no global reset")
}
