import AppKit

/// The Standbar desk (a desk with up and down chevrons), drawn for the menu bar in the color of
/// today's standing pace.
/// Geometry follows assets/icons/svg/standbar-mark.svg (1024 × 1024, y down), without the ring.
enum MenuBarIcon {
    private static var cache: [Pace: NSImage] = [:]

    static func image(pace: Pace) -> NSImage {
        if let cached = cache[pace] { return cached }
        let img = draw(color: pace.color)
        img.accessibilityDescription = "Standbar: \(pace.label)"
        cache[pace] = img
        return img
    }

    private static func draw(color: NSColor) -> NSImage {
        // Bounds of the desk and chevrons in the mark's coordinates (chevron strokes included).
        let bounds = CGRect(x: 277, y: 304, width: 470, height: 382)
        let size = NSSize(width: 22, height: 18)
        let image = NSImage(size: size, flipped: true) { rect in
            guard let cg = NSGraphicsContext.current?.cgContext else { return false }
            let scale = min(rect.width / bounds.width, rect.height / bounds.height)
            cg.translateBy(x: (rect.width - bounds.width * scale) / 2, y: (rect.height - bounds.height * scale) / 2)
            cg.scaleBy(x: scale, y: scale)
            cg.translateBy(x: -bounds.minX, y: -bounds.minY)

            cg.setFillColor(color.cgColor)
            cg.addPath(CGPath(roundedRect: CGRect(x: 277, y: 452, width: 470, height: 70), cornerWidth: 20, cornerHeight: 20, transform: nil))
            cg.addPath(CGPath(roundedRect: CGRect(x: 322, y: 500, width: 62, height: 186), cornerWidth: 18, cornerHeight: 18, transform: nil))
            cg.addPath(CGPath(roundedRect: CGRect(x: 640, y: 500, width: 62, height: 186), cornerWidth: 18, cornerHeight: 18, transform: nil))
            cg.fillPath()
            cg.setStrokeColor(color.cgColor)
            cg.setLineWidth(40)
            cg.setLineCap(.round)
            cg.setLineJoin(.round)
            cg.move(to: CGPoint(x: 460, y: 376)); cg.addLine(to: CGPoint(x: 512, y: 324)); cg.addLine(to: CGPoint(x: 564, y: 376))
            cg.move(to: CGPoint(x: 460, y: 592)); cg.addLine(to: CGPoint(x: 512, y: 644)); cg.addLine(to: CGPoint(x: 564, y: 592))
            cg.strokePath()
            return true
        }
        image.isTemplate = false
        return image
    }
}
