import AppKit

enum MenuBarState { case idle, recording, busy }

/// The F2 key cap in one color. The cap stays put; what is in it shows the state: opening quotes and a
/// text cursor when idle, a solid cap with both cut out when recording, three dots when recognizing.
/// A template image, so macOS colors it for light, dark and highlighted menu bars.
func menuBarIcon(_ state: MenuBarState) -> NSImage {
    let image = NSImage(size: NSSize(width: 21, height: 16), flipped: true) { _ in
        NSColor.black.set()
        // One even-odd fill. Erasing the glyph afterwards could also erase the menu bar behind them.
        let shape = NSBezierPath()
        shape.windingRule = .evenOdd
        func cap(_ inset: Double) {
            shape.appendRoundedRect(NSRect(x: 1, y: 0, width: 19, height: 16).insetBy(dx: inset, dy: inset),
                                    xRadius: 4.7 - inset, yRadius: 4.7 - inset)
        }
        cap(0)
        if state != .recording { cap(1.4) }
        if state == .busy {
            for x in [6.1, 9.5, 12.9] { shape.appendOval(in: NSRect(x: x, y: 7, width: 2, height: 2)) }
        } else {
            for x in [5, 9.5] {
                func p(_ dx: Double, _ dy: Double) -> NSPoint { NSPoint(x: x + dx * 0.75, y: 5 + dy * 0.75) }
                shape.move(to: p(0, 4))
                shape.curve(to: p(4.6, 0), controlPoint1: p(0, 1.6), controlPoint2: p(2, 0))
                shape.line(to: p(4.6, 1.4))
                shape.curve(to: p(2.8, 3.5), controlPoint1: p(3.5, 1.8), controlPoint2: p(2.8, 2.6))
                shape.line(to: p(4.2, 3.5))
                shape.curve(to: p(5, 4.3), controlPoint1: p(4.7, 3.5), controlPoint2: p(5, 3.8))
                shape.line(to: p(5, 7))
                shape.curve(to: p(4, 8), controlPoint1: p(5, 7.6), controlPoint2: p(4.6, 8))
                shape.line(to: p(1, 8))
                shape.curve(to: p(0, 7), controlPoint1: p(0.4, 8), controlPoint2: p(0, 7.6))
                shape.close()
            }
            shape.appendRoundedRect(NSRect(x: 14.5, y: 3.5, width: 1.5, height: 9), xRadius: 0.75, yRadius: 0.75)
        }
        shape.fill()
        return true
    }
    image.isTemplate = true
    image.accessibilityDescription = "Sayfall"
    return image
}
