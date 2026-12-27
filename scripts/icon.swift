import AppKit

// Vector source for the app icon. Run via build-app.sh.
let folder = URL(fileURLWithPath: CommandLine.arguments[1], isDirectory: true)
let mint = NSColor(srgbRed: 0.39, green: 0.96, blue: 0.80, alpha: 1)
let navy = NSColor(srgbRed: 0.045, green: 0.105, blue: 0.16, alpha: 1)
for size in [16, 32, 128, 256, 512] {
    for factor in [1, 2] {
        let pixels = size * factor
        let bitmap = NSBitmapImageRep(
            bitmapDataPlanes: nil, pixelsWide: pixels, pixelsHigh: pixels,
            bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
            colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0
        )!
        NSGraphicsContext.saveGraphicsState()
        let graphics = NSGraphicsContext(bitmapImageRep: bitmap)!
        NSGraphicsContext.current = graphics
        let ratio = CGFloat(pixels) / 128
        graphics.cgContext.scaleBy(x: ratio, y: ratio)
        let base = NSBezierPath(roundedRect: NSRect(x: 10, y: 10, width: 108, height: 108),
                                xRadius: 25, yRadius: 25)
        navy.setFill()
        base.fill()
        let hand = NSBezierPath()
        hand.move(to: NSPoint(x: 38, y: 77))
        hand.curve(to: NSPoint(x: 56, y: 52), controlPoint1: NSPoint(x: 13, y: 50),
                   controlPoint2: NSPoint(x: 53, y: 34))
        hand.line(to: NSPoint(x: 45, y: 85))
        hand.curve(to: NSPoint(x: 56, y: 88), controlPoint1: NSPoint(x: 42, y: 94),
                   controlPoint2: NSPoint(x: 53, y: 97))
        hand.line(to: NSPoint(x: 65, y: 65))
        hand.line(to: NSPoint(x: 64, y: 96))
        hand.curve(to: NSPoint(x: 76, y: 96), controlPoint1: NSPoint(x: 64, y: 105),
                   controlPoint2: NSPoint(x: 76, y: 105))
        hand.line(to: NSPoint(x: 78, y: 66))
        hand.line(to: NSPoint(x: 86, y: 84))
        hand.curve(to: NSPoint(x: 97, y: 79), controlPoint1: NSPoint(x: 90, y: 92),
                   controlPoint2: NSPoint(x: 101, y: 87))
        hand.line(to: NSPoint(x: 89, y: 47))
        hand.curve(to: NSPoint(x: 35, y: 44), controlPoint1: NSPoint(x: 82, y: 21),
                   controlPoint2: NSPoint(x: 51, y: 19))
        hand.lineWidth = 5.5
        hand.lineJoinStyle = .round
        hand.lineCapStyle = .round
        mint.setStroke()
        hand.stroke()
        NSColor.white.setFill()
        NSBezierPath(ovalIn: NSRect(x: 29, y: 71, width: 13, height: 13)).fill()
        NSGraphicsContext.restoreGraphicsState()
        let filename = "icon_\(size)x\(size)\(factor == 2 ? "@2x" : "").png"
        try bitmap.representation(using: .png, properties: [:])!.write(to: folder.appendingPathComponent(filename))
    }
}
