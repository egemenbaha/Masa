import CoreGraphics

/// A snapshot of the display's transfer table. Never assume a linear calibration.
struct TransferCurve: Equatable {
    let red: [Float]
    let green: [Float]
    let blue: [Float]

    init?(red: [Float], green: [Float], blue: [Float]) {
        guard (2...65536).contains(red.count), red.count == green.count, green.count == blue.count else { return nil }
        for c in [red, green, blue] {
            guard c.allSatisfy({ (0...1).contains($0) }),
                  c.last! > c[0], zip(c, c.dropFirst()).allSatisfy({ $0 <= $1 }) else { return nil }
        }
        self.red = red
        self.green = green
        self.blue = blue
    }

    /// Compose the screen filter *before* calibration. Use the original table on
    /// every edit, including slider drags. No inverse gamma or division by black.
    func applying(_ filter: Filter) -> TransferCurve? {
        guard filter.visible else { return self }
        let (r, g, b, strength) = filter.tint.rgba
        let a = Double(strength * filter.amount)
        let noise = Double(filter.grainOpacity)
        // Keep the tint and the mean of the grain at the display output. The
        // small spatial variation is drawn separately, upstream of this table.
        let gain = (1 - a) * (1 - noise)
        let last = red.count - 1
        func map(_ table: [Float], tint: CGFloat) -> [Float] {
            let bias = (a * Double(tint) * (1 - noise) + 0.5 * noise) * Double(last)
            return table.indices.map { index in
                let x = min(Double(last), max(0, Double(index) * gain + bias))
                let lo = Int(x)
                let delta = table[min(last, lo + 1)] - table[lo]
                return table[lo] + Float(x - Double(lo)) * delta
            }
        }
        return TransferCurve(red: map(red, tint: r), green: map(green, tint: g), blue: map(blue, tint: b))
    }

    func matches(_ other: TransferCurve, tolerance: Float = 0.0001) -> Bool {
        guard red.count == other.red.count else { return false }
        for (lhs, rhs) in [(red, other.red), (green, other.green), (blue, other.blue)] {
            for i in lhs.indices where abs(lhs[i] - rhs[i]) > tolerance { return false }
        }
        return true
    }
}

protocol TransferIO {
    func read(_ id: CGDirectDisplayID) -> TransferCurve?
    func write(_ curve: TransferCurve, to id: CGDirectDisplayID) -> Bool
}

struct QuartzTransfer: TransferIO {
    func read(_ id: CGDirectDisplayID) -> TransferCurve? {
        guard CGDisplayIsOnline(id) != 0, CGDisplayMirrorsDisplay(id) == kCGNullDirectDisplay else { return nil }
        let capacity = CGDisplayGammaTableCapacity(id)
        guard (2...65536).contains(capacity) else { return nil }
        var r = [Float](repeating: 0, count: Int(capacity)), g = r, b = r
        var n: UInt32 = 0
        guard CGGetDisplayTransferByTable(id, capacity, &r, &g, &b, &n) == .success,
              n > 1, n <= capacity else { return nil }
        if n < capacity {
            r.removeLast(Int(capacity - n))
            g.removeLast(Int(capacity - n))
            b.removeLast(Int(capacity - n))
        }
        return TransferCurve(red: r, green: g, blue: b)
    }

    func write(_ curve: TransferCurve, to id: CGDirectDisplayID) -> Bool {
        guard CGDisplayIsOnline(id) != 0, CGDisplayMirrorsDisplay(id) == kCGNullDirectDisplay else { return false }
        return CGSetDisplayTransferByTable(id, UInt32(curve.red.count), curve.red, curve.green, curve.blue) == .success
    }
}

/// The output lookup table is downstream of the window compositor. A temporary
/// occlusion of an NSPanel cannot remove its contribution to the displayed tone.
@MainActor final class DisplayTone {
    private struct Entry {
        let original: TransferCurve
        let applied: TransferCurve
        let filter: Filter
    }
    private let io: TransferIO
    private var entries: [CGDirectDisplayID: Entry] = [:]
    private var fallback: Set<CGDirectDisplayID> = []

    init(io: TransferIO) { self.io = io }

    /// Retain the original table if a disconnected display cannot be read.
    /// On reconnect an unchanged Masa curve must never become its own baseline.
    private func restore(_ id: CGDirectDisplayID) {
        guard let entry = entries[id] else { return }
        // A reconfiguration can cause a transient read or write failure.
        // Recheck ownership before every attempt. Never reset other displays.
        for _ in 0..<2 {
            guard let current = io.read(id) else { continue }
            if !current.matches(entry.applied) {
                entries.removeValue(forKey: id)
                return
            }
            if io.write(entry.original, to: id),
               let after = io.read(id), !after.matches(entry.applied) {
                entries.removeValue(forKey: id)
                return
            }
        }
    }

    func release(except connected: Set<CGDirectDisplayID> = []) {
        fallback.formIntersection(connected)
        for id in Array(entries.keys) where !connected.contains(id) { restore(id) }
    }

    func isActive(_ id: CGDirectDisplayID) -> Bool { entries[id] != nil }

    /// A focus notification never tears down a healthy table. Reconcile only
    /// after a real reset or a competing color utility changing the output.
    func changed(_ id: CGDirectDisplayID) -> Bool {
        guard let entry = entries[id], let live = io.read(id) else { return false }
        return !live.matches(entry.applied)
    }

    /// True means only texture should be drawn in the window. An unsupported
    /// display can use the full overlay independently of other displays.
    func apply(_ filter: Filter, to id: CGDirectDisplayID) -> Bool {
        guard filter.visible else {
            fallback.remove(id)
            restore(id)
            return false
        }
        if fallback.contains(id) {
            restore(id)
            return entries[id] != nil
        }
        guard let current = io.read(id) else { return entries[id] != nil }
        let base: TransferCurve
        if let prior = entries[id] {
            if current.matches(prior.applied) {
                if filter == prior.filter { return true }
            } else if !current.matches(prior.original) {
                entries.removeValue(forKey: id)
                fallback.insert(id)
                return false
            }
            base = prior.original
        } else {
            base = current
        }
        guard let target = base.applying(filter), !target.matches(base),
              io.write(target, to: id) else {
            restore(id)
            fallback.insert(id)
            return entries[id] != nil
        }

        // Verify support, allowing hardware rounding. Only claim tables we
        // actually set. A temporary read error must not cause double tinting.
        let result = io.read(id)
        if let result, !result.matches(target, tolerance: 0.00055) {
            // A coarsely quantized write needs to be undone before we add
            // an overlay. Do not claim an unrelated third-party curve.
            if result.matches(target, tolerance: 0.004), !result.matches(base) {
                entries[id] = Entry(original: base, applied: result, filter: filter)
            }
            restore(id)
            fallback.insert(id)
            return entries[id] != nil
        }
        entries[id] = Entry(original: base, applied: result ?? target, filter: filter)
        return true
    }
}
