import AppKit

/// The Standbar mark (a desk with up and down chevrons inside a progress ring), drawn as a
/// template image for the menu bar. The ring shows today's standing progress.
/// Geometry follows assets/icons/svg/standbar-mark.svg (1024 × 1024, y down).
enum MenuBarIcon {
    private static var cache: [Int: NSImage] = [:]

    /// `progress` is 0…1; it's rounded to 5 % steps so the image is redrawn rarely.
    static func image(progress: Double) -> NSImage {
        let step = Int((min(max(progress, 0), 1) * 20).rounded())
        if let cached = cache[step] { return cached }
        let fraction = Double(step) / 20
        let size = NSSize(width: 18, height: 18)
        let image = NSImage(size: size, flipped: true) { rect in
            guard let cg = NSGraphicsContext.current?.cgContext else { return false }
            // The mark's ring spans 102…922 of 1024; scale so it fills the 18 pt square.
            let scale = rect.width / 820
            cg.scaleBy(x: scale, y: scale)
            cg.translateBy(x: -102, y: -102)

            let center = CGPoint(x: 512, y: 512), radius: CGFloat = 348
            // Track
            cg.setStrokeColor(NSColor.black.withAlphaComponent(0.35).cgColor)
            cg.setLineWidth(70)
            cg.addEllipse(in: CGRect(x: center.x - radius, y: center.y - radius, width: radius * 2, height: radius * 2))
            cg.strokePath()
            // Progress arc, clockwise from 12 o'clock (y points down, so clockwise is increasing angle)
            if fraction > 0 {
                cg.setStrokeColor(NSColor.black.cgColor)
                cg.setLineCap(.round)
                let start = -CGFloat.pi / 2
                cg.addArc(center: center, radius: radius, startAngle: start,
                          endAngle: start + CGFloat(fraction) * 2 * .pi, clockwise: false)
                cg.strokePath()
            }
            // Desk and chevrons, drawn a little heavier than the app icon so they read at 18 pt
            cg.setFillColor(NSColor.black.cgColor)
            cg.addPath(CGPath(roundedRect: CGRect(x: 277, y: 452, width: 470, height: 70), cornerWidth: 20, cornerHeight: 20, transform: nil))
            cg.addPath(CGPath(roundedRect: CGRect(x: 322, y: 500, width: 62, height: 186), cornerWidth: 18, cornerHeight: 18, transform: nil))
            cg.addPath(CGPath(roundedRect: CGRect(x: 640, y: 500, width: 62, height: 186), cornerWidth: 18, cornerHeight: 18, transform: nil))
            cg.fillPath()
            cg.setStrokeColor(NSColor.black.cgColor)
            cg.setLineWidth(40)
            cg.setLineCap(.round)
            cg.setLineJoin(.round)
            cg.move(to: CGPoint(x: 460, y: 376)); cg.addLine(to: CGPoint(x: 512, y: 324)); cg.addLine(to: CGPoint(x: 564, y: 376))
            cg.move(to: CGPoint(x: 460, y: 592)); cg.addLine(to: CGPoint(x: 512, y: 644)); cg.addLine(to: CGPoint(x: 564, y: 592))
            cg.strokePath()
            return true
        }
        image.isTemplate = true
        image.accessibilityDescription = "Standbar"
        cache[step] = image
        return image
    }
}
