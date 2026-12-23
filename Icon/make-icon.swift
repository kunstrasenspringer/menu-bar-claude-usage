// Draws the app icon. Usage: swift Icon/make-icon.swift <output.iconset>
import AppKit

let out = URL(fileURLWithPath: CommandLine.arguments[1])
try FileManager.default.createDirectory(at: out, withIntermediateDirectories: true)

func color(_ hex: Int, _ alpha: CGFloat = 1) -> NSColor {
    NSColor(srgbRed: CGFloat(hex >> 16 & 255) / 255, green: CGFloat(hex >> 8 & 255) / 255,
            blue: CGFloat(hex & 255) / 255, alpha: alpha)
}

/// Everything is laid out on a 1024-point canvas and scaled down.
func draw() {
    let tile = NSBezierPath(roundedRect: NSRect(x: 100, y: 100, width: 824, height: 824), xRadius: 186, yRadius: 186)
    NSGraphicsContext.saveGraphicsState()
    let shadow = NSShadow()
    shadow.shadowColor = color(0x000000, 0.3)
    shadow.shadowBlurRadius = 24 * scale
    shadow.shadowOffset = NSSize(width: 0, height: -10 * scale)
    shadow.set()
    color(0xC75F3E).setFill()
    tile.fill()
    NSGraphicsContext.restoreGraphicsState()
    NSGradient(starting: color(0xE88F6B), ending: color(0xB94F30))!.draw(in: tile, angle: -90)

    // Gauge: 240 degree sweep, open at the bottom, filled to 65%.
    let center = NSPoint(x: 512, y: 472), radius: CGFloat = 256
    let start: CGFloat = 210, sweep: CGFloat = 240, level: CGFloat = 0.65
    func arc(_ fraction: CGFloat, _ stroke: NSColor) {
        let path = NSBezierPath()
        path.appendArc(withCenter: center, radius: radius, startAngle: start,
                       endAngle: start - sweep * fraction, clockwise: true)
        path.lineWidth = 76
        path.lineCapStyle = .round
        stroke.setStroke()
        path.stroke()
    }
    arc(1, color(0x6E2A16, 0.4))
    arc(level, color(0xFFF8F0))

    let angle = (start - sweep * level) * .pi / 180
    let needle = NSBezierPath()
    needle.move(to: center)
    needle.line(to: NSPoint(x: center.x + cos(angle) * 158, y: center.y + sin(angle) * 158))
    needle.lineWidth = 44
    needle.lineCapStyle = .round
    color(0xFFF8F0).setStroke()
    needle.stroke()
    color(0xFFF8F0).setFill()
    NSBezierPath(ovalIn: NSRect(x: center.x - 52, y: center.y - 52, width: 104, height: 104)).fill()
}

var scale: CGFloat = 1  // Shadows ignore the drawing transform, so they are scaled by hand.
for points in [16, 32, 128, 256, 512] {
    for factor in [1, 2] {
        let pixels = points * factor
        // macOS puts 16 and 32 pixel images in a grey frame. Without them it scales down a larger one.
        if pixels < 64 { continue }
        let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: pixels, pixelsHigh: pixels,
                                   bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                                   colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
        NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
        scale = CGFloat(pixels) / 1024
        let transform = NSAffineTransform()
        transform.scale(by: scale)
        transform.concat()
        draw()
        let name = "icon_\(points)x\(points)\(factor == 2 ? "@2x" : "").png"
        try rep.representation(using: .png, properties: [:])!.write(to: out.appendingPathComponent(name))
    }
}
