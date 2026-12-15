import AppKit

/// The menu bar icon: the app icon's cup and S-shaped steam, drawn as a template image so
/// it follows the light and dark menu bar. More steam means more awake: an empty cup for
/// off, one wisp for Keep Awake, three wisps (the app icon itself) for Lid Closed.
enum MenuBarIcon {
    /// Points on a side. The status bar is 22 pt tall; the drawing fills almost all of it.
    static let size: CGFloat = 20

    /// Used from the main thread only (status item updates).
    private static var cache: [AwakeLevel: NSImage] = [:]

    static func image(for level: AwakeLevel) -> NSImage {
        if let image = cache[level] { return image }
        let image = NSImage(size: NSSize(width: size, height: size), flipped: true) { _ in
            draw(level)
            return true
        }
        image.isTemplate = true
        image.accessibilityDescription = description(of: level)
        cache[level] = image
        return image
    }

    private static func description(of level: AwakeLevel) -> String {
        switch level {
        case .off: return "Extra Shot: Sleep Enabled"
        case .awake: return "Extra Shot: Keep Awake"
        case .lidClosed: return "Extra Shot: Keep Awake With Lid Closed"
        }
    }

    // The shapes are laid out on a 24-unit grid (y grows downward, as in the design SVG);
    // the view box below crops it to the drawing.
    private static let viewOrigin = CGPoint(x: -0.8, y: -0.6)
    private static let viewSide: CGFloat = 23.6

    private static func draw(_ level: AwakeLevel) {
        let scale = size / viewSide
        let transform = NSAffineTransform()
        transform.scale(by: scale)
        transform.translateX(by: -viewOrigin.x, yBy: -viewOrigin.y)
        transform.concat()
        NSColor.black.set()

        let handle = NSBezierPath(ovalIn: NSRect(x: 19.1 - 2.5, y: 12.9 - 2.5, width: 5, height: 5))
        handle.lineWidth = 1.9
        handle.stroke()

        if level == .off {
            let body = bowl(left: 2.7, right: 17.1, top: 10.9, bottom: 17.7)
            body.lineWidth = 1.8
            body.lineJoinStyle = .round
            body.stroke()
            let saucer = NSBezierPath()
            saucer.move(to: NSPoint(x: 1, y: 21))
            saucer.line(to: NSPoint(x: 19, y: 21))
            saucer.lineWidth = 1.9
            saucer.lineCapStyle = .round
            saucer.stroke()
            return
        }

        bowl(left: 1.8, right: 18, top: 10, bottom: 18.6).fill()
        NSBezierPath(ovalIn: NSRect(x: 10 - 9.6, y: 20.9 - 1.6, width: 19.2, height: 3.2)).fill()

        if level == .awake {
            wisp(x: 9.9, top: 0.8)
        } else {
            wisp(x: 5.4, top: 2.2)
            wisp(x: 9.9, top: 0.8)
            wisp(x: 14.4, top: 2.2)
        }
    }

    /// The cup: a flat rim and a rounded bottom (two quadratic curves meeting at the middle).
    private static func bowl(left: CGFloat, right: CGFloat, top: CGFloat, bottom: CGFloat) -> NSBezierPath {
        let mid = (left + right) / 2
        let path = NSBezierPath()
        path.move(to: NSPoint(x: left, y: top))
        path.line(to: NSPoint(x: right, y: top))
        quad(path, to: NSPoint(x: mid, y: bottom), control: NSPoint(x: right, y: bottom))
        quad(path, to: NSPoint(x: left, y: top), control: NSPoint(x: left, y: bottom))
        path.close()
        return path
    }

    /// One S-shaped wisp of steam rising from just above the rim.
    private static func wisp(x: CGFloat, top: CGFloat) {
        let base: CGFloat = 8.6, sway: CGFloat = 1.8
        let mid = (base + top) / 2
        let path = NSBezierPath()
        path.move(to: NSPoint(x: x, y: base))
        path.curve(to: NSPoint(x: x, y: mid),
                   controlPoint1: NSPoint(x: x - sway, y: base - 1.5),
                   controlPoint2: NSPoint(x: x - sway, y: mid + 0.6))
        path.curve(to: NSPoint(x: x, y: top),
                   controlPoint1: NSPoint(x: x + sway, y: mid - 0.6),
                   controlPoint2: NSPoint(x: x + sway, y: top + 1.5))
        path.lineWidth = 2
        path.lineCapStyle = .round
        path.stroke()
    }

    /// A quadratic Bézier segment, written as the equivalent cubic one.
    private static func quad(_ path: NSBezierPath, to end: NSPoint, control: NSPoint) {
        let start = path.currentPoint
        path.curve(to: end,
                   controlPoint1: NSPoint(x: start.x + 2 / 3 * (control.x - start.x),
                                          y: start.y + 2 / 3 * (control.y - start.y)),
                   controlPoint2: NSPoint(x: end.x + 2 / 3 * (control.x - end.x),
                                          y: end.y + 2 / 3 * (control.y - end.y)))
    }
}
