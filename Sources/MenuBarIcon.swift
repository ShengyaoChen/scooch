import AppKit

/// The app icon in miniature: a big window and the strip it pushed off the edge.
/// Outlined, the strip in gray, with the front window filled in when there is a pair.
/// With the middle window in front there is a strip on both sides.
enum MenuBarIcon {
    static func image(front: Side?) -> NSImage {
        let size = NSSize(width: 22, height: 18)
        let image = NSImage(size: size, flipped: false) { _ in
            guard let context = NSGraphicsContext.current?.cgContext else { return false }
            if front == .middle { drawMiddle(context, size.width); return true }
            if front == .right { // mirrored, strip on the left
                context.translateBy(x: size.width, y: 0)
                context.scaleBy(x: -1, y: 1)
            }
            context.setLineWidth(1.5) // whole pixels on Retina, like all the edges below
            context.addPath(window(inset: 0.75))
            context.strokePath()
            // Part-transparent, so it looks gray on both light and dark menu bars.
            context.saveGState()
            context.setAlpha(0.45)
            context.addPath(strip(inset: 0.75))
            context.strokePath()
            context.restoreGState()
            if front != nil {
                context.addPath(window(inset: 0))
                context.fillPath()
            }
            return true
        }
        image.isTemplate = true // macOS colours it to suit the menu bar
        switch front {
        case nil: image.accessibilityDescription = "Scooch, no pair"
        case .left: image.accessibilityDescription = "Scooch, left window in front"
        case .middle: image.accessibilityDescription = "Scooch, middle window in front"
        case .right: image.accessibilityDescription = "Scooch, right window in front"
        }
        return image
    }

    private static func drawMiddle(_ context: CGContext, _ width: CGFloat) {
        // A slightly narrower window in the centre leaves room for two strips.
        context.addPath(CGPath(roundedRect: CGRect(x: 5, y: 2, width: 12, height: 14),
                               cornerWidth: cornerRadius, cornerHeight: cornerRadius, transform: nil))
        context.fillPath()
        context.setLineWidth(1.5)
        context.setAlpha(0.45)
        for mirrored in [false, true] {
            context.saveGState()
            if mirrored { context.translateBy(x: width, y: 0); context.scaleBy(x: -1, y: 1) }
            context.translateBy(x: 2, y: 0)
            context.addPath(strip(inset: 0.75))
            context.strokePath()
            context.restoreGState()
        }
    }

    private static let cornerRadius: CGFloat = 3

    private static func window(inset: CGFloat) -> CGPath {
        CGPath(roundedRect: CGRect(x: 1, y: 2, width: 14, height: 14).insetBy(dx: inset, dy: inset),
               cornerWidth: cornerRadius - inset, cornerHeight: cornerRadius - inset, transform: nil)
    }

    /// Open on the right, as if it carries on past the edge.
    private static func strip(inset: CGFloat) -> CGPath {
        let left = 16.5 + inset, right: CGFloat = 21, bottom = 2 + inset, top = 16 - inset
        let path = CGMutablePath()
        path.move(to: CGPoint(x: right, y: bottom))
        path.addArc(tangent1End: CGPoint(x: left, y: bottom), tangent2End: CGPoint(x: left, y: top), radius: cornerRadius - inset)
        path.addArc(tangent1End: CGPoint(x: left, y: top), tangent2End: CGPoint(x: right, y: top), radius: cornerRadius - inset)
        path.addLine(to: CGPoint(x: right, y: top))
        return path
    }
}
