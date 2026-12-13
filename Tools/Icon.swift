import AppKit

// Render vector geometry for every Finder and Dock scale.
func renderIcon(pixels: Int) -> Data {
    let bitmap = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: pixels, pixelsHigh: pixels,
        bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
        colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
    let ctx = NSGraphicsContext(bitmapImageRep: bitmap)!
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = ctx
    let scale = CGFloat(pixels) / 1024
    ctx.cgContext.scaleBy(x: scale, y: scale)
    let background = NSBezierPath(roundedRect: NSRect(x: 100, y: 100, width: 824, height: 824),
                                  xRadius: 185, yRadius: 185)
    NSGraphicsContext.saveGraphicsState()
    let shadow = NSShadow()
    shadow.shadowColor = NSColor.black.withAlphaComponent(0.35)
    shadow.shadowBlurRadius = 32
    shadow.shadowOffset = NSSize(width: 0, height: -19)
    shadow.set()
    NSColor.black.setFill()
    background.fill()
    NSGraphicsContext.restoreGraphicsState()
    NSGradient(starting: NSColor(srgbRed: 0.21, green: 0.245, blue: 0.33, alpha: 1),
               ending: NSColor(srgbRed: 0.04, green: 0.055, blue: 0.10, alpha: 1))!.draw(in: background, angle: -65)
    NSColor.white.withAlphaComponent(0.13).setStroke()
    background.lineWidth = 6
    background.stroke()
    let bars: [(CGFloat, CGFloat, NSColor, NSColor)] = [
        (336, 312, NSColor(srgbRed: 0.47, green: 0.81, blue: 1, alpha: 1),
                   NSColor(srgbRed: 0.23, green: 0.49, blue: 1, alpha: 1)),
        (512, 530, NSColor(srgbRed: 0.51, green: 1, blue: 0.84, alpha: 1),
                   NSColor(srgbRed: 0.00, green: 0.72, blue: 0.64, alpha: 1)),
        (688, 408, NSColor(srgbRed: 1, green: 0.82, blue: 0.48, alpha: 1),
                   NSColor(srgbRed: 1, green: 0.51, blue: 0.29, alpha: 1))
    ]
    ctx.cgContext.concatenate(CGAffineTransform(a: 1, b: 0, c: 0.155, d: 1, tx: -79.36, ty: 0))
    for (x, height, start, end) in bars {
        let path = NSBezierPath(roundedRect: NSRect(x: x - 63, y: 512 - height / 2, width: 126, height: height),
                                xRadius: 63, yRadius: 63)
        NSGradient(starting: start, ending: end)!.draw(in: path, angle: -90)
    }
    NSGraphicsContext.restoreGraphicsState()
    return bitmap.representation(using: .png, properties: [:])!
}

let directory = URL(fileURLWithPath: CommandLine.arguments[1], isDirectory: true)
try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
for base in [16, 32, 128, 256, 512] {
    for scale in [1, 2] {
        let suffix = scale == 1 ? "" : "@2x"
        try renderIcon(pixels: base * scale).write(to: directory.appendingPathComponent("icon_\(base)x\(base)\(suffix).png"))
    }
}
