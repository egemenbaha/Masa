import AppKit
import Carbon.HIToolbox

// Coordinates in the typeset sheet are measured in bp from the upper left.
// Only the lettering is supplied by TeX. Controls stay native and keyboard-accessible.
@MainActor final class PrintSheet {
    let document: CGPDFDocument
    let page: CGPDFPage
    init?(url: URL) {
        guard let doc = CGPDFDocument(url as CFURL), let pg = doc.page(at: 1) else { return nil }
        document = doc
        page = pg
    }

    func printArea(_ area: CGRect, into dest: CGRect) {
        guard let c = NSGraphicsContext.current?.cgContext else { return }
        c.saveGState()
        c.clip(to: dest)
        c.translateBy(x: dest.minX, y: dest.minY)
        c.scaleBy(x: dest.width / area.width, y: -dest.height / area.height)
        c.translateBy(x: -area.minX, y: area.minY - page.getBoxRect(.mediaBox).height)
        c.drawPDFPage(page)
        c.restoreGState()
    }

    func label(_ y: CGFloat, x: CGFloat, at midY: CGFloat, width: CGFloat = 136) {
        let src = CGRect(x: 220-width/2, y: y-15, width: width, height: 30)
        printArea(src, into: CGRect(x: x-width/2, y: midY-15, width: width, height: 30))
    }

    func glyph(enabled: Bool) -> NSImage {
        let image = NSImage(size: NSSize(width: 23, height: 20), flipped: true) { [self] _ in
            printArea(CGRect(x: 206, y: 669, width: 28, height: 28),
                      into: CGRect(x: 0, y: -1, width: 23, height: 23))
            if enabled {
                NSColor.black.setFill()
                NSBezierPath(roundedRect: NSRect(x: 3, y: 18, width: 17, height: 1.5),
                             xRadius: 0.75, yRadius: 0.75).fill()
            }
            return true
        }
        image.isTemplate = true
        return image
    }
}

private let ink = NSColor(srgbRed: 0.13, green: 0.145, blue: 0.133, alpha: 1)
private let rule = NSColor(srgbRed: 0.79, green: 0.78, blue: 0.73, alpha: 1)
private let stock = NSColor(srgbRed: 0.994, green: 0.99, blue: 0.973, alpha: 1)

@MainActor private func disk(_ center: CGPoint, _ radius: CGFloat, _ color: NSColor) {
    color.setFill()
    NSBezierPath(ovalIn: NSRect(x: center.x-radius, y: center.y-radius, width: 2*radius, height: 2*radius)).fill()
}

@MainActor final class Press: NSButton {
    enum Purpose { case tint(Tint), power, quit, hidePanel }
    let sheet: PrintSheet
    let purpose: Purpose
    var selected = false { didSet { needsDisplay = true } }
    var tap: () -> Void = {}
    override var isFlipped: Bool { true }
    override var acceptsFirstResponder: Bool { true }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    override func drawFocusRingMask() {
        NSBezierPath(roundedRect: bounds.insetBy(dx: 2, dy: 2), xRadius: 6, yRadius: 6).fill()
    }
    override var focusRingMaskBounds: NSRect { bounds }

    init(_ purpose: Purpose, _ plate: PrintSheet, frame: NSRect) {
        self.purpose = purpose
        sheet = plate
        super.init(frame: frame)
        isBordered = false
        setButtonType(.momentaryChange)
        focusRingType = .exterior
        title = ""
        target = self
        action = #selector(activate)
        switch purpose {
        case .tint(let tone): setAccessibilityLabel(tone.title)
        case .power: setAccessibilityLabel("Turn Filter On")
        case .hidePanel: setAccessibilityLabel("Hide panel")
        case .quit: setAccessibilityLabel("Quit Masa")
        }
    }
    required init?(coder: NSCoder) { fatalError() }
    @objc private func activate() { tap() }

    override func draw(_ dirty: NSRect) {
        let x = bounds.midX, y = bounds.midY
        switch purpose {
        case .tint(let tone):
            let activeArea = NSRect(x: 0, y: 2, width: bounds.width, height: bounds.height-4)
            if isHighlighted {
                ink.withAlphaComponent(0.065).setFill()
                NSBezierPath(roundedRect: activeArea, xRadius: 6, yRadius: 6).fill()
            }
            let r = tone == .amber ? 26.0 : (tone == .paper ? 22.0 : 16.0)
            let dot = CGPoint(x: x-r-9, y: y)
            let (red, green, blue, a) = tone.rgba
            let color = NSColor(srgbRed: red, green: green, blue: blue, alpha: a + 0.12)
            if selected { disk(dot, 10.1, ink); disk(dot, 8.5, stock) }
            disk(dot, 6.8, color)
            sheet.label(320 + CGFloat(tone.rawValue)*36, x: x+12, at: y, width: 88)
            if selected {
                ink.setFill()
                NSRect(x: 0, y: bounds.maxY-2, width: bounds.width, height: 2).fill()
            }
        case .power:
            (isHighlighted ? NSColor(white: 0.31, alpha: 1) : ink).setFill()
            NSBezierPath(roundedRect: bounds, xRadius: 6, yRadius: 6).fill()
            sheet.label(selected ? 572 : 536, x: x, at: y)
        case .hidePanel:
            let center = CGPoint(x: x, y: y)
            disk(center, 10, ink.withAlphaComponent(isHighlighted ? 0.21 : 0.085))
            let mark = NSBezierPath()
            mark.lineWidth = 1.55
            mark.lineCapStyle = .round
            for sign: CGFloat in [-1, 1] {
                mark.move(to: NSPoint(x: x-3.5, y: y-3.5*sign))
                mark.line(to: NSPoint(x: x+3.5, y: y+3.5*sign))
            }
            ink.setStroke()
            mark.stroke()
        case .quit:
            if isHighlighted {
                ink.withAlphaComponent(0.08).setFill()
                NSBezierPath(roundedRect: bounds, xRadius: 6, yRadius: 6).fill()
            }
            sheet.label(500, x: x, at: y, width: 54)
        }
    }
}

@MainActor final class FineSliderCell: NSSliderCell {
    override func drawBar(inside rect: NSRect, flipped: Bool) {
        let y = rect.midY-1
        rule.setFill()
        NSRect(x: rect.minX, y: y, width: rect.width, height: 2).fill()
        let end = max(rect.minX, min(rect.maxX, knobRect(flipped: flipped).midX))
        ink.setFill()
        NSRect(x: rect.minX, y: y, width: end-rect.minX, height: 2).fill()
    }
    override func drawKnob(_ knobRect: NSRect) {
        let center = CGPoint(x: knobRect.midX, y: knobRect.midY)
        disk(center, 7.5, ink)
        disk(center, isHighlighted ? 3.8 : 5.4, stock)
    }
}

@MainActor final class FilterPanel: NSView {
    static let size = NSSize(width: 440, height: 514)
    override var isFlipped: Bool { true }
    let sheet: PrintSheet
    private(set) var settings = Filter()
    // The display already tints the whole panel when output filtering is active.
    var previewUsesDisplayTone = false {
        didSet { if oldValue != previewUsesDisplayTone { needsDisplay = true } }
    }
    var changed: (Filter) -> Void = { _ in }
    var quit: () -> Void = {}
    private(set) var picks = [Press]()
    let power: Press
    let exit: Press
    let hidePanel: Press
    private let shortcutLabel = NSTextField(labelWithString: "")
    let strength = NSSlider()
    let texture = NSSlider()

    init(sheet: PrintSheet) {
        self.sheet = sheet
        power = Press(.power, sheet, frame: NSRect(x: 238, y: 453, width: 172, height: 41))
        hidePanel = Press(.hidePanel, sheet, frame: NSRect(x: 385, y: 10, width: 30, height: 30))
        exit = Press(.quit, sheet, frame: NSRect(x: 20, y: 453, width: 57, height: 41))
        super.init(frame: NSRect(origin: .zero, size: Self.size))
        appearance = NSAppearance(named: .aqua)
        for tone in Tint.allCases {
            let i = tone.rawValue
            let button = Press(.tint(tone), sheet,
                frame: NSRect(x: 30 + CGFloat(i)*380/3, y: 303, width: 380/3, height: 45))
            button.tap = { [weak self] in self?.select(tone) }
            picks.append(button)
            addSubview(button)
        }
        for (i, slider) in [strength, texture].enumerated() {
            slider.cell = FineSliderCell()
            slider.isVertical = false
            slider.controlSize = .regular
            slider.frame = NSRect(x: 124, y: 360+CGFloat(i)*40, width: 227, height: 25)
            slider.minValue = 0; slider.maxValue = 100
            slider.isContinuous = true
            slider.target = self; slider.action = #selector(adjust(_:))
            slider.setAccessibilityLabel(i == 0 ? "Intensity" : "Grain")
            addSubview(slider)
        }
        power.tap = { [weak self] in self?.toggle() }
        exit.tap = { [weak self] in self?.quit() }
        exit.toolTip = "Quit Masa (⌘Q)"
        hidePanel.tap = { [weak self] in self?.window?.orderOut(nil) }
        addSubview(hidePanel)
        shortcutLabel.frame = NSRect(x: 107, y: 17, width: 197, height: 16)
        shortcutLabel.alignment = .center
        shortcutLabel.font = .systemFont(ofSize: 12, weight: .medium)
        shortcutLabel.textColor = ink.withAlphaComponent(0.72)
        addSubview(shortcutLabel)
        setShortcut(nil)
        addSubview(power)
        addSubview(exit)
        refresh()
    }
    required init?(coder: NSCoder) { fatalError() }

    func setShortcut(_ shortcut: String?) {
        shortcutLabel.stringValue = shortcut.map { "Panel  " + $0 } ?? "Reopen Masa from Finder"
        let reopen = shortcut.map { "Press " + $0 + " to reopen." } ?? "Reopen Masa from Finder."
        hidePanel.toolTip = "Hide panel and keep Masa running. " + reopen
    }

    func select(_ tone: Tint) {
        settings.tint = tone
        refresh()
    }
    func toggle() {
        settings.enabled.toggle()
        refresh()
    }
    @objc private func adjust(_ sender: NSSlider) {
        settings.intensity = Int(strength.doubleValue.rounded())
        settings.grain = Int(texture.doubleValue.rounded())
        refresh()
    }
    private func refresh() {
        for (i, button) in picks.enumerated() {
            button.selected = i == settings.tint.rawValue
            button.setAccessibilityLabel(Tint.allCases[i].title + (button.selected ? ", selected" : ""))
        }
        strength.doubleValue = Double(settings.intensity)
        texture.doubleValue = Double(settings.grain)
        power.selected = settings.enabled
        power.setAccessibilityLabel(settings.enabled ? "Turn Filter Off" : "Turn Filter On")
        needsDisplay = true
        changed(settings)
    }

    override func draw(_ dirty: NSRect) {
        guard let context = NSGraphicsContext.current?.cgContext else { return }
        stock.setFill()
        NSBezierPath(roundedRect: bounds, xRadius: 14, yRadius: 14).fill()
        let title = NSRect(x: 0, y: 0, width: 440, height: 108)
        sheet.printArea(title, into: title)
        let active = settings.enabled
        sheet.label(active ? 644 : 608, x: 359, at: 25, width: 40)
        disk(CGPoint(x: 337, y: 25), 3.35, active ?
             NSColor(srgbRed: 0.16, green: 0.40, blue: 0.29, alpha: 1) :
             NSColor(white: 0.59, alpha: 1))
        let proof = NSRect(x: 30, y: 110, width: 380, height: 182)
        NSColor.white.setFill()
        proof.fill()
        sheet.printArea(proof, into: proof)
        settings.draw(over: proof, in: context, textureOnly: previewUsesDisplayTone)
        ink.withAlphaComponent(0.14).setStroke()
        let border = NSBezierPath(rect: proof.insetBy(dx: 0.25, dy: 0.25))
        border.lineWidth = 0.5
        border.stroke()
        rule.setFill()
        for y in [347.0, 435.0] { NSRect(x: 30, y: y, width: 380, height: 0.8).fill() }
        sheet.label(428, x: 63, at: 372, width: 95)
        sheet.label(464, x: 52, at: 412, width: 68)
        let font = NSFont(name: "TimesNewRomanPSMT", size: 16) ?? NSFont.systemFont(ofSize: 15)
        let attr: [NSAttributedString.Key: Any] = [.font: font, .foregroundColor: ink]
        for (i, n) in [settings.intensity, settings.grain].enumerated() {
            let str = "\(n)%" as NSString
            let size = str.size(withAttributes: attr)
            str.draw(at: NSPoint(x: 410-size.width, y: 372+CGFloat(i)*40-size.height/2), withAttributes: attr)
        }
    }
}

/// Register only the panel shortcut. No keyboard event monitor is needed.
@MainActor final class PanelShortcut {
    private var registration: EventHotKeyRef?
    private var handler: EventHandlerRef?
    private static let identifier = EventHotKeyID(signature: 0x4D617361, id: 1) // Masa
    private(set) var keys: String?
    var onPress: () -> Void = {}

    func start() {
        guard handler == nil else { return }
        var type = EventTypeSpec(eventClass: OSType(kEventClassKeyboard),
                                 eventKind: UInt32(kEventHotKeyPressed))
        let status = InstallEventHandler(GetApplicationEventTarget(), { _, event, context in
            guard let event, let context else { return OSStatus(eventNotHandledErr) }
            var key = EventHotKeyID()
            let result = GetEventParameter(event, EventParamName(kEventParamDirectObject),
                                           EventParamType(typeEventHotKeyID), nil,
                                           MemoryLayout<EventHotKeyID>.size, nil, &key)
            guard result == noErr else { return OSStatus(eventNotHandledErr) }
            // The application event target delivers this handler on the main thread.
            return MainActor.assumeIsolated {
                guard key.signature == PanelShortcut.identifier.signature, key.id == PanelShortcut.identifier.id else {
                    return OSStatus(eventNotHandledErr)
                }
                let shortcut = Unmanaged<PanelShortcut>.fromOpaque(context).takeUnretainedValue()
                shortcut.onPress()
                return noErr
            }
        }, 1, &type, Unmanaged.passUnretained(self).toOpaque(), &handler)
        guard status == noErr else { return }
        for (modifiers, name) in [(controlKey | optionKey | cmdKey, "⌃⌥⌘M"),
                                  (controlKey | optionKey | shiftKey, "⌃⌥⇧M")] {
            if RegisterEventHotKey(UInt32(kVK_ANSI_M), UInt32(modifiers), Self.identifier,
                                   GetApplicationEventTarget(), 0, &registration) == noErr {
                keys = name
                return
            }
        }
        stop()
    }

    func stop() {
        if let registration { UnregisterEventHotKey(registration) }
        if let handler { RemoveEventHandler(handler) }
        registration = nil
        handler = nil
        keys = nil
    }
}
