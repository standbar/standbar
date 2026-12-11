// Generates all Standbar icon assets for macOS, iOS, Android, and Web.
// Usage: swift generate.swift <icons-root-dir>
import AppKit

let root = CommandLine.arguments[1]
let fm = FileManager.default

func ensureDir(_ path: String) {
    try! fm.createDirectory(atPath: path, withIntermediateDirectories: true)
}

enum Style {
    case fullBleed               // iOS, Android Play Store, apple-touch-icon, PWA
    case rounded(inset: CGFloat) // macOS (inset 0.10), web rounded favicons (inset 0.0)
    case adaptiveForeground      // Android 108dp foreground (transparent bg, scaled to safe zone)
    case adaptiveBackground      // Android 108dp solid cobalt bg
    case adaptiveMonochrome      // Android 13+ white monochrome foreground
    case maskable                // PWA maskable (extra padding inside safe zone)
}

func drawEmblem(in cg: CGContext, size: CGFloat, monochrome: Bool = false) {
    cg.saveGState()
    cg.scaleBy(x: size / 1024.0, y: size / 1024.0)

    let trackColor = monochrome
        ? CGColor(srgbRed: 1, green: 1, blue: 1, alpha: 0.35)
        : CGColor(srgbRed: 0x4B / 255.0, green: 0x84 / 255.0, blue: 0xF5 / 255.0, alpha: 1)
    let arcColor = monochrome
        ? CGColor(srgbRed: 1, green: 1, blue: 1, alpha: 1)
        : CGColor(srgbRed: 0x2A / 255.0, green: 0xD9 / 255.0, blue: 0xB1 / 255.0, alpha: 1)
    let white = CGColor(srgbRed: 1, green: 1, blue: 1, alpha: 1)

    // Progress ring track
    cg.setStrokeColor(trackColor)
    cg.setLineWidth(62)
    cg.addEllipse(in: CGRect(x: 512 - 348, y: 512 - 348, width: 696, height: 696))
    cg.strokePath()

    // Progress ring active arc (75% clockwise from 12 o'clock to 9 o'clock)
    cg.setStrokeColor(arcColor)
    cg.setLineWidth(62)
    cg.setLineCap(.round)
    cg.addArc(center: CGPoint(x: 512, y: 512), radius: 348, startAngle: -.pi / 2, endAngle: .pi, clockwise: false)
    cg.strokePath()

    // Up chevron
    cg.setStrokeColor(white)
    cg.setLineWidth(24)
    cg.setLineCap(.round)
    cg.setLineJoin(.round)
    cg.move(to: CGPoint(x: 468, y: 394))
    cg.addLine(to: CGPoint(x: 512, y: 350))
    cg.addLine(to: CGPoint(x: 556, y: 394))
    cg.strokePath()

    // Standing desk tabletop
    cg.setFillColor(white)
    cg.addPath(CGPath(roundedRect: CGRect(x: 297, y: 451, width: 430, height: 62), cornerWidth: 16, cornerHeight: 16, transform: nil))
    cg.fillPath()

    // Standing desk legs
    cg.addPath(CGPath(roundedRect: CGRect(x: 332, y: 500, width: 42, height: 176), cornerWidth: 14, cornerHeight: 14, transform: nil))
    cg.addPath(CGPath(roundedRect: CGRect(x: 650, y: 500, width: 42, height: 176), cornerWidth: 14, cornerHeight: 14, transform: nil))
    cg.fillPath()

    // Down chevron
    cg.setStrokeColor(white)
    cg.setLineWidth(24)
    cg.setLineCap(.round)
    cg.setLineJoin(.round)
    cg.move(to: CGPoint(x: 468, y: 574))
    cg.addLine(to: CGPoint(x: 512, y: 618))
    cg.addLine(to: CGPoint(x: 556, y: 574))
    cg.strokePath()

    cg.restoreGState()
}

func render(_ px: Int, style: Style) -> Data {
    let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: px, pixelsHigh: px, bitsPerSample: 8,
                               samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB,
                               bytesPerRow: 0, bitsPerPixel: 0)!
    NSGraphicsContext.saveGraphicsState()
    let ctx = NSGraphicsContext(bitmapImageRep: rep)!
    NSGraphicsContext.current = ctx
    let cg = ctx.cgContext
    let s = CGFloat(px)
    let bg = CGColor(srgbRed: 0x1B / 255.0, green: 0x51 / 255.0, blue: 0xDC / 255.0, alpha: 1)

    cg.translateBy(x: 0, y: s)
    cg.scaleBy(x: 1, y: -1)

    switch style {
    case .fullBleed:
        cg.setFillColor(bg)
        cg.fill(CGRect(x: 0, y: 0, width: s, height: s))
        drawEmblem(in: cg, size: s)

    case .rounded(let insetFrac):
        let inset = s * insetFrac
        let r = CGRect(x: inset, y: inset, width: s - 2 * inset, height: s - 2 * inset)
        let corner = r.width * 0.225
        cg.addPath(CGPath(roundedRect: r, cornerWidth: corner, cornerHeight: corner, transform: nil))
        cg.clip()
        cg.setFillColor(bg)
        cg.fill(r)
        cg.translateBy(x: r.origin.x, y: r.origin.y)
        drawEmblem(in: cg, size: r.width)

    case .adaptiveForeground:
        // Android adaptive icon: 108dp canvas, 66dp safe zone (~0.66 of canvas)
        let inner = s * 0.68
        let offset = (s - inner) / 2
        cg.translateBy(x: offset, y: offset)
        drawEmblem(in: cg, size: inner)

    case .adaptiveBackground:
        cg.setFillColor(bg)
        cg.fill(CGRect(x: 0, y: 0, width: s, height: s))

    case .adaptiveMonochrome:
        let inner = s * 0.68
        let offset = (s - inner) / 2
        cg.translateBy(x: offset, y: offset)
        drawEmblem(in: cg, size: inner, monochrome: true)

    case .maskable:
        // PWA maskable: safe zone is central 80%
        cg.setFillColor(bg)
        cg.fill(CGRect(x: 0, y: 0, width: s, height: s))
        let inner = s * 0.80
        let offset = (s - inner) / 2
        cg.translateBy(x: offset, y: offset)
        drawEmblem(in: cg, size: inner)
    }

    NSGraphicsContext.restoreGraphicsState()
    return rep.representation(using: .png, properties: [:])!
}

func save(_ data: Data, to relPath: String) {
    let full = "\(root)/\(relPath)"
    ensureDir((full as NSString).deletingLastPathComponent)
    try! data.write(to: URL(fileURLWithPath: full))
}

// 1. macOS
let iconset = "\(root)/macos/AppIcon.iconset"
try? fm.removeItem(atPath: iconset)
ensureDir(iconset)
for base in [16, 32, 128, 256, 512] {
    try! render(base, style: .rounded(inset: 0.1)).write(to: URL(fileURLWithPath: "\(iconset)/icon_\(base)x\(base).png"))
    try! render(base * 2, style: .rounded(inset: 0.1)).write(to: URL(fileURLWithPath: "\(iconset)/icon_\(base)x\(base)@2x.png"))
}
save(render(1024, style: .rounded(inset: 0.1)), to: "macos/AppIcon-1024.png")

// 2. iOS (Xcode single-size 1024x1024 full-bleed)
save(render(1024, style: .fullBleed), to: "ios/AppIcon-1024.png")

// 3. Android (Play Store, Adaptive layers, Monochrome, legacy mipmaps)
save(render(512, style: .fullBleed), to: "android/ic_launcher_playstore.png")
save(render(432, style: .adaptiveForeground), to: "android/ic_launcher_foreground.png")
save(render(432, style: .adaptiveBackground), to: "android/ic_launcher_background.png")
save(render(432, style: .adaptiveMonochrome), to: "android/ic_launcher_monochrome.png")
let mipmaps: [(String, Int)] = [
    ("mipmap-mdpi", 48),
    ("mipmap-hdpi", 72),
    ("mipmap-xhdpi", 96),
    ("mipmap-xxhdpi", 144),
    ("mipmap-xxxhdpi", 192),
]
for (dir, px) in mipmaps {
    save(render(px, style: .rounded(inset: 0.04)), to: "android/\(dir)/ic_launcher.png")
}

// 4. Web & Favicon (standbar.day)
save(render(16, style: .rounded(inset: 0)), to: "web/favicon-16x16.png")
save(render(32, style: .rounded(inset: 0)), to: "web/favicon-32x32.png")
save(render(48, style: .rounded(inset: 0)), to: "web/favicon-48x48.png")
save(render(180, style: .fullBleed), to: "web/apple-touch-icon.png")
save(render(192, style: .fullBleed), to: "web/icon-192.png")
save(render(512, style: .fullBleed), to: "web/icon-512.png")
save(render(512, style: .maskable), to: "web/icon-512-maskable.png")

print("Generated all PNGs and macOS iconset.")
