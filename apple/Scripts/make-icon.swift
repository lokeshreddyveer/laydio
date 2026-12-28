// Draws Laydio's app icon: a deep-black squircle lit from below by a green glow, with the five-bar level-meter mark.
// Usage: swift Scripts/make-icon.swift <output.iconset>
import AppKit

let ios = CommandLine.arguments.contains("--ios")          // iPhone and iPad: a full square, opaque (the system rounds it)
let out = URL(fileURLWithPath: CommandLine.arguments.dropFirst().first { $0 != "--ios" } ?? "AppIcon.iconset")
try? FileManager.default.createDirectory(at: out, withIntermediateDirectories: true)

func render(_ side: Int) -> Data {
    let s = CGFloat(side)
    let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: side, pixelsHigh: side, bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                               colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
    let ctx = NSGraphicsContext.current!.cgContext
    let inset = ios ? 0 : s * 0.098, body = CGRect(x: inset, y: inset, width: s - 2 * inset, height: s - 2 * inset)
    let corner = ios ? 0 : body.width * 0.225
    let shape = CGPath(roundedRect: body, cornerWidth: corner, cornerHeight: corner, transform: nil)
    // drop shadow
    ctx.saveGState(); ctx.setShadow(offset: CGSize(width: 0, height: -s * 0.012), blur: s * 0.03, color: NSColor.black.withAlphaComponent(0.45).cgColor)
    ctx.addPath(shape); ctx.setFillColor(NSColor(red: 0.02, green: 0.02, blue: 0.025, alpha: 1).cgColor); ctx.fillPath(); ctx.restoreGState()
    ctx.saveGState(); ctx.addPath(shape); ctx.clip()
    let space = CGColorSpaceCreateDeviceRGB()
    // green glow rising from the floor of the stage
    let glow = CGGradient(colorsSpace: space, colors: [NSColor(red: 0.12, green: 0.85, blue: 0.45, alpha: 0.85).cgColor, NSColor(red: 0.06, green: 0.42, blue: 0.3, alpha: 0.35).cgColor, NSColor(red: 0, green: 0, blue: 0, alpha: 0).cgColor] as CFArray, locations: [0, 0.45, 1])!
    ctx.drawRadialGradient(glow, startCenter: CGPoint(x: s / 2, y: body.minY - s * 0.05), startRadius: 0, endCenter: CGPoint(x: s / 2, y: body.minY - s * 0.05), endRadius: s * 0.75, options: [])
    // top sheen
    let sheen = CGGradient(colorsSpace: space, colors: [NSColor.white.withAlphaComponent(0.10).cgColor, NSColor.white.withAlphaComponent(0).cgColor] as CFArray, locations: [0, 1])!
    ctx.drawLinearGradient(sheen, start: CGPoint(x: s / 2, y: body.maxY), end: CGPoint(x: s / 2, y: body.midY), options: [])
    // the mark: five rounded bars
    let heights: [CGFloat] = [0.40, 0.70, 0.92, 0.58, 0.34]
    let markW = body.width * 0.56, gap = markW * 0.06, barW = (markW - gap * 4) / 5, markH = body.height * 0.5
    let x0 = body.midX - markW / 2
    for (i, h) in heights.enumerated() {
        let bh = markH * h
        let r = CGRect(x: x0 + CGFloat(i) * (barW + gap), y: body.midY - bh / 2, width: barW, height: bh)
        let bar = CGPath(roundedRect: r, cornerWidth: barW / 2, cornerHeight: barW / 2, transform: nil)
        ctx.saveGState(); ctx.setShadow(offset: .zero, blur: s * 0.035, color: NSColor(red: 0.2, green: 0.9, blue: 0.5, alpha: 0.9).cgColor)
        ctx.addPath(bar); ctx.clip()
        let fill = CGGradient(colorsSpace: space, colors: [NSColor(red: 0.42, green: 0.95, blue: 0.6, alpha: 1).cgColor, NSColor(red: 0.12, green: 0.8, blue: 0.4, alpha: 1).cgColor] as CFArray, locations: [0, 1])!
        ctx.drawLinearGradient(fill, start: CGPoint(x: r.midX, y: r.maxY), end: CGPoint(x: r.midX, y: r.minY), options: [])
        ctx.restoreGState()
    }
    ctx.restoreGState()
    // a fine rim of light
    ctx.addPath(shape); ctx.setStrokeColor(NSColor.white.withAlphaComponent(0.10).cgColor); ctx.setLineWidth(max(1, s * 0.004)); ctx.strokePath()
    NSGraphicsContext.restoreGraphicsState()
    return rep.representation(using: .png, properties: [:])!
}

if ios {
    // the App Store refuses an icon with an alpha channel, so the opaque render is redrawn without one
    let rep = NSBitmapImageRep(data: render(1024))!
    let flat = CGContext(data: nil, width: 1024, height: 1024, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)!
    flat.draw(rep.cgImage!, in: CGRect(x: 0, y: 0, width: 1024, height: 1024))
    let file = out.appendingPathComponent("AppIcon-1024.png")
    let dest = CGImageDestinationCreateWithURL(file as CFURL, "public.png" as CFString, 1, nil)!
    CGImageDestinationAddImage(dest, flat.makeImage()!, nil)
    CGImageDestinationFinalize(dest)
    print("✔ \(out.path)"); exit(0)
}
for (name, side) in [("16x16", 16), ("16x16@2x", 32), ("32x32", 32), ("32x32@2x", 64), ("128x128", 128), ("128x128@2x", 256), ("256x256", 256), ("256x256@2x", 512), ("512x512", 512), ("512x512@2x", 1024)] {
    try render(side).write(to: out.appendingPathComponent("icon_\(name).png"))
}
print("✔ \(out.path)")
