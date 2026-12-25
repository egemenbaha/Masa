import AppKit

// Small, self-contained build tool for the app icon. No icon fonts are installed.
@main struct Icon {
    static func main() throws {
        let source = URL(fileURLWithPath: CommandLine.arguments[1])
        let output = URL(fileURLWithPath: CommandLine.arguments[2])
        func chunk(_ kind: String, _ payload: Data) -> Data {
            var data = Data(kind.utf8)
            var count = UInt32(payload.count + 8).bigEndian
            withUnsafeBytes(of: &count) { data.append(contentsOf: $0) }
            data.append(payload)
            return data
        }
        let types = [16: ["icp4", "ic11"], 32: ["icp5", "ic12"], 128: ["ic07", "ic13"],
                     256: ["ic08", "ic14"], 512: ["ic09", "ic10"]]
        var frames = Data()
        let doc = CGPDFDocument(source as CFURL)!
        let page = doc.page(at: 1)!
        for nominal in [16, 32, 128, 256, 512] {
            for scale in [1, 2] {
                let n = nominal * scale
                let b = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: n, pixelsHigh: n, bitsPerSample: 8,
                        samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB,
                        bytesPerRow: 0, bitsPerPixel: 0)!
                let gc = NSGraphicsContext(bitmapImageRep: b)!
                let c = gc.cgContext
                c.scaleBy(x: CGFloat(n)/128, y: CGFloat(n)/128)
                c.addPath(CGPath(roundedRect: CGRect(x: 10, y: 10, width: 108, height: 108),
                                 cornerWidth: 24, cornerHeight: 24, transform: nil))
                c.setFillColor(CGColor(srgbRed: 0.966, green: 0.937, blue: 0.87, alpha: 1))
                c.setStrokeColor(CGColor(srgbRed: 0.40, green: 0.36, blue: 0.28, alpha: 0.45))
                c.setLineWidth(0.65)
                c.drawPath(using: .fillStroke)
                c.saveGState()
                c.clip(to: CGRect(x: 15, y: 19, width: 98, height: 90))
                c.translateBy(x: 62, y: 65)
                c.scaleBy(x: 0.85, y: 0.85)
                c.translateBy(x: -220, y: -85)
                c.drawPDFPage(page)
                c.restoreGState()
                c.setFillColor(CGColor(srgbRed: 0.58, green: 0.29, blue: 0.15, alpha: 1))
                c.fill(CGRect(x: 30, y: 29, width: 68, height: 1.65))
                let png = b.representation(using: .png, properties: [:])!
                frames.append(chunk(types[nominal]![scale-1], png))
            }
        }
        try chunk("icns", frames).write(to: output)
    }
}
