import AppKit

extension InputMode {
    var capsuleTitle: String { self == .prompt ? L("指令") : title }
}

// About one second of real microphone peaks. The release envelope smooths out
// gaps between audio callbacks without generating activity during silence.
struct LevelHistory {
    static let count = 22
    private(set) var bars = Array(repeating: CGFloat.zero, count: count)

    mutating func push(_ peak: Float) {
        let amplitude = peak.isFinite ? min(1, max(0.00001, peak)) : 0.00001
        let level = min(1, max(0, (20 * log10(Double(amplitude)) + 52) / 44))
        let previous = bars.last ?? 0
        bars.removeFirst()
        bars.append(max(CGFloat(level), previous > 0.04 ? previous * 0.60 : 0))
    }
}

enum CapsuleLayout {
    // The E design is drawn on a 334 × 46 grid with room for a two-character mode name.
    static let grid = NSSize(width: 334, height: 46)
    static let height: CGFloat = 39
    static let scale = height / grid.height
    static let titleFont = NSFont.systemFont(ofSize: 15, weight: .semibold)

    /// Extra grid width for longer mode names. One value per language, so modes do not resize the capsule.
    static func extra(for titles: [String]) -> CGFloat {
        let widest = titles.map { ($0 as NSString).size(withAttributes: [.font: titleFont]).width }.max() ?? 0
        return max(0, ceil(widest - 31))
    }
    // Measured once per interface language. Main thread only, like all drawing here.
    private static var measured: (language: AppLanguage, extra: CGFloat)?
    static var extra: CGFloat {
        let language = L10n.current
        if let measured, measured.language == language { return measured.extra }
        let value = extra(for: InputMode.allCases.map(\.capsuleTitle))
        measured = (language, value)
        return value
    }
    static var width: CGFloat { ceil((grid.width + extra) * scale) }

    /// Whole seconds left, only during the last 30.
    static func remaining(_ elapsed: TimeInterval, limit: TimeInterval) -> Int? {
        let left = limit - elapsed
        return left > 30 ? nil : max(0, Int(left.rounded(.up)))
    }
    static func clock(_ elapsed: TimeInterval) -> String {
        let seconds = max(0, Int(elapsed))
        return String(format: "%02d:%02d", seconds / 60, seconds % 60)
    }

    // All rectangles use AppKit screen coordinates. Order: the user's own position, then a
    // whole small input field, then only the caret when the editor fills most of the screen.
    static func frame(width: CGFloat, visible: NSRect, field: NSRect? = nil, avoiding caret: NSRect?,
                      raised: Bool = false, saved: NSPoint? = nil) -> NSRect {
        let width = min(width, max(1, visible.width - 20))
        if let saved {
            return NSRect(x: max(visible.minX, min(saved.x - width / 2, visible.maxX - width)),
                          y: max(visible.minY, min(saved.y, visible.maxY - height)), width: width, height: height)
        }
        // Without a known input, leave room for the usual place of a chat box.
        let bottom = raised ? min(raisedOffset, max(46, visible.height - height - 8)) : 46
        var box = NSRect(x: floor(visible.midX - width / 2), y: visible.minY + bottom, width: width, height: height)
        if let field, field.intersects(visible), field.height <= visible.height * 0.45 {
            guard box.intersects(field.insetBy(dx: -4, dy: -4)) else { return box }
            let above = field.maxY + 14
            let below = field.minY - 14 - height
            if above + height <= visible.maxY - 8 { box.origin.y = above; return box }
            if below >= visible.minY + 8 { box.origin.y = below; return box }
        }
        if let caret, box.intersects(caret.insetBy(dx: -12, dy: -12)) {
            box.origin.y = min(visible.maxY - height - 8, caret.maxY + 18)
        }
        return box
    }
    static let raisedOffset: CGFloat = 200

    static func hintFrame(width: CGFloat, capsule: NSRect, visible: NSRect) -> NSRect {
        let x = max(visible.minX, min(capsule.midX - width / 2, visible.maxX - width))
        let below = capsule.minY - 6 - HintView.height
        return NSRect(x: x, y: below >= visible.minY ? below : capsule.maxY + 6, width: width, height: HintView.height)
    }
}

/// Where the user dropped the capsule: horizontal center and bottom edge, relative to one display.
struct CapsulePositions {
    private static let key = "capsulePositions"
    let defaults: UserDefaults

    func load(_ display: String) -> NSPoint? {
        guard let all = defaults.dictionary(forKey: Self.key), let pair = all[display] as? [Double],
              pair.count == 2, pair.allSatisfy(\.isFinite) else { return nil }
        return NSPoint(x: pair[0], y: pair[1])
    }
    func save(_ point: NSPoint?, for display: String) {
        var all = defaults.dictionary(forKey: Self.key) ?? [:]
        all[display] = point.map { [Double($0.x), Double($0.y)] }
        defaults.set(all, forKey: Self.key)
    }
}

// A quiet second line under the capsule. It never takes mouse events.
final class HintView: NSView {
    static let height: CGFloat = 24
    private static let font = NSFont.systemFont(ofSize: 12, weight: .medium)
    override var isFlipped: Bool { true }
    var text = "" {
        didSet { setAccessibilityLabel(text); needsDisplay = true }
    }
    var fittingWidth: CGFloat { ceil((text as NSString).size(withAttributes: [.font: Self.font]).width) + 24 }

    override func draw(_ dirtyRect: NSRect) {
        let dark = effectiveAppearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
        let pill = NSBezierPath(roundedRect: bounds.insetBy(dx: 0.5, dy: 0.5), xRadius: 11.5, yRadius: 11.5)
        (dark ? NSColor(srgbRed: 0.10, green: 0.12, blue: 0.18, alpha: 1) : .white).setFill()
        pill.fill()
        (dark ? NSColor(srgbRed: 0.19, green: 0.64, blue: 1, alpha: 0.45) : NSColor(white: 0, alpha: 0.08)).setStroke()
        pill.stroke()
        let attrs: [NSAttributedString.Key: Any] = [
            .font: Self.font, .foregroundColor: dark ? NSColor(white: 1, alpha: 0.92) : NSColor(white: 0.12, alpha: 1)]
        let size = (text as NSString).size(withAttributes: attrs)
        (text as NSString).draw(at: NSPoint(x: bounds.midX - size.width / 2, y: bounds.midY - size.height / 2), withAttributes: attrs)
    }
}

/// A correction that could go into the dictionary, with up to two buttons and a way to close it.
struct CapsuleOffer: Equatable {
    enum Button: Equatable { case add, edit, undo, close }
    var heard: String
    var written: String
    /// The spelling of an existing entry that is about to be replaced.
    var replaced: String?
    /// Already in the dictionary.
    var done = false

    var buttons: [Button] { done ? [.undo] : replaced == nil ? [.edit, .add, .close] : [.edit, .close] }
    func title(_ button: Button) -> String {
        switch button {
        case .add: return L("加入词库")
        case .edit: return replaced == nil ? L("修改") : L("修改词条")
        case .undo: return L("撤销")
        case .close: return "×"
        }
    }
    var primary: Button? { done ? nil : replaced == nil ? .add : .edit }
    static func short(_ text: String) -> String { text.count > 18 ? text.prefix(10) + "…" + text.suffix(6) : text }
    var spoken: String {
        heard + " → " + written + ", " + (done ? L("已加入词库") : buttons.filter { $0 != .close }.map(title).joined(separator: ", "))
    }
}

// The native E design is drawn in points. No mockup screenshots are included in the bundle.
final class CapsuleView: NSView {
    override var isFlipped: Bool { true }
    private var mode: InputMode?
    private var note = false
    private var history = LevelHistory()
    private var elapsed = "00:00"
    private var ending = false
    private var canCancel = true
    private var message = ""
    private(set) var offer: CapsuleOffer?
    var onButton: ((CapsuleOffer.Button) -> Void)?
    // Small text does not shrink with the capsule: 12.5 pt for messages and 11 pt for Esc on screen.
    private let messageFont = NSFont.systemFont(ofSize: 12.5 / CapsuleLayout.scale, weight: .medium)
    private let escFont = NSFont.systemFont(ofSize: 11 / CapsuleLayout.scale, weight: .medium)
    private var area: NSRect {
        NSRect(x: 0, y: 0, width: bounds.width / CapsuleLayout.scale, height: CapsuleLayout.grid.height)
    }
    private var spokenHelp = ""

    // Dragging. Screen coordinates, because the window moves under the pointer.
    enum Drag { case began, moved(NSSize), ended, reset }
    var onDrag: ((Drag) -> Void)?
    var pointer: () -> NSPoint = { NSEvent.mouseLocation }
    private var grabbed: NSPoint?
    private var moving = false
    override var mouseDownCanMoveWindow: Bool { false }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    override func mouseDown(with event: NSEvent) {
        grabbed = pointer()
        moving = false
    }
    override func mouseDragged(with event: NSEvent) {
        guard let grabbed else { return }
        let now = pointer()
        let offset = NSSize(width: now.x - grabbed.x, height: now.y - grabbed.y)
        if !moving {
            guard hypot(offset.width, offset.height) >= 3 else { return } // Ignore a shaky click.
            moving = true
            onDrag?(.began)
        }
        onDrag?(.moved(offset))
    }
    override func mouseUp(with event: NSEvent) {
        guard grabbed != nil else { return }
        grabbed = nil
        if moving { moving = false; onDrag?(.ended) }
        else if let offer, let button = button(at: convert(event.locationInWindow, from: nil), offer) { onButton?(button) }
        else if event.clickCount == 2 { onDrag?(.reset) }
    }

    func start(mode: InputMode, note: Bool = false, escape: Bool, instruction: String) {
        self.mode = mode
        self.note = note
        offer = nil
        canCancel = escape
        history = LevelHistory()
        elapsed = "00:00"
        ending = false
        spokenHelp = (note ? L("笔记") : L("听写")) + ", " + instruction + ", " + (escape ? L("Esc 取消") : L("从菜单取消"))
        setAccessibilityLabel(note ? spokenHelp : mode.title + ", " + spokenHelp)
        needsDisplay = true
    }

    // The input was identified after recording began. Keep the level history and clock.
    func change(mode: InputMode) {
        guard self.mode != nil else { return }
        self.mode = mode
        setAccessibilityLabel(mode.title + ", " + spokenHelp)
        needsDisplay = true
    }

    func advance(peak: Float, seconds: TimeInterval, limit: TimeInterval = .infinity) {
        guard mode != nil else { return }
        history.push(peak)
        // The minus sign keeps the time left apart from the time recorded.
        let left = CapsuleLayout.remaining(seconds, limit: limit)
        ending = left != nil
        elapsed = left.map { "−" + CapsuleLayout.clock(TimeInterval($0)).dropFirst() } ?? CapsuleLayout.clock(seconds)
        // Only the bars and the clock change. Skip redrawing the key cap 20 times a second.
        let k = CapsuleLayout.scale
        setNeedsDisplay(NSRect(x: (115 + CapsuleLayout.extra) * k, y: 7 * k, width: 168 * k, height: 32 * k))
    }

    func status(_ text: String) -> CGFloat {
        mode = nil
        offer = nil
        message = text
        setAccessibilityLabel(text)
        needsDisplay = true
        let needed = (text as NSString).size(withAttributes: [.font: messageFont]).width + 88
        return max(CapsuleLayout.width, ceil(needed * CapsuleLayout.scale))
    }

    // MARK: An offer with buttons

    private let termFont = NSFont.systemFont(ofSize: 15, weight: .semibold)
    private let buttonFont = NSFont.systemFont(ofSize: 12.5 / CapsuleLayout.scale, weight: .semibold)
    private func wide(_ text: String, _ font: NSFont) -> CGFloat { ceil((text as NSString).size(withAttributes: [.font: font]).width) }

    /// Text from left to right, with the font, whether it is quiet, and whether it is crossed out.
    private func parts(_ offer: CapsuleOffer) -> [(text: String, font: NSFont, quiet: Bool, struck: Bool)] {
        var parts = [(CapsuleOffer.short(offer.heard), messageFont, true, false), ("→", messageFont, true, false)]
        if let old = offer.replaced, !offer.done { parts.append((CapsuleOffer.short(old), messageFont, true, true)) }
        parts.append((CapsuleOffer.short(offer.written), termFont, false, false))
        if offer.done { parts.append((L("已加入词库"), messageFont, true, false)) }
        return parts
    }

    func show(_ offer: CapsuleOffer) -> CGFloat {
        mode = nil
        self.offer = offer
        setAccessibilityLabel(offer.spoken)
        needsDisplay = true
        let text = parts(offer).reduce(CGFloat(0)) { $0 + wide($1.text, $1.font) + 9 }
        let buttons = offer.buttons.reduce(CGFloat(0)) { $0 + ($1 == .close ? 28 : wide(offer.title($1), buttonFont) + 31) }
        return ceil((66 + text + 14 + buttons + 10) * CapsuleLayout.scale)
    }

    /// Button frames on the drawing grid, from the right edge.
    private func frames(_ offer: CapsuleOffer) -> [(CapsuleOffer.Button, NSRect)] {
        var right = area.width - 10
        return offer.buttons.reversed().map { button in
            let width = button == .close ? 22 : wide(offer.title(button), buttonFont) + 24
            defer { right -= width + 7 }
            return (button, NSRect(x: right - width, y: 9.5, width: width, height: 27))
        }
    }
    private func button(at point: NSPoint, _ offer: CapsuleOffer) -> CapsuleOffer.Button? {
        let k = CapsuleLayout.scale, spot = NSPoint(x: point.x / k, y: point.y / k)
        return frames(offer).first { $0.1.insetBy(dx: -3, dy: -6).contains(spot) }?.0
    }
    /// The middle of a button in this view, for tests.
    func center(of button: CapsuleOffer.Button) -> NSPoint? {
        offer.flatMap { frames($0).first { $0.0 == button } }.map { NSPoint(x: $0.1.midX * CapsuleLayout.scale, y: $0.1.midY * CapsuleLayout.scale) }
    }
    override func accessibilityCustomActions() -> [NSAccessibilityCustomAction]? {
        offer.map { offer in
            offer.buttons.map { button in
                NSAccessibilityCustomAction(name: button == .close ? L("关闭") : offer.title(button)) { [weak self] in
                    self?.onButton?(button)
                    return true
                }
            }
        }
    }
    override func resetCursorRects() {
        guard let offer else { return }
        let k = CapsuleLayout.scale
        for (_, r) in frames(offer) { addCursorRect(NSRect(x: r.minX * k, y: r.minY * k, width: r.width * k, height: r.height * k), cursor: .pointingHand) }
    }

    private func draw(_ offer: CapsuleOffer, ink: NSColor) {
        let quiet = ink.withAlphaComponent(0.62)
        var x: CGFloat = 66
        for part in parts(offer) {
            let width = wide(part.text, part.font), color = part.quiet ? quiet : ink
            label(part.text, center: x + width / 2, font: part.font, color: color)
            if part.struck {
                quiet.setFill()
                NSRect(x: x - 1, y: area.midY - 0.5, width: width + 2, height: 1.2).fill()
            }
            x += width + 9
        }
        for (button, frame) in frames(offer) {
            if button == .close {
                label("×", center: frame.midX, font: .systemFont(ofSize: 20), color: quiet)
                continue
            }
            let primary = button == offer.primary
            (primary ? NSColor(srgbRed: 0.08, green: 0.39, blue: 1, alpha: 1) : ink.withAlphaComponent(0.09)).setFill()
            pill(frame, 13.5).fill()
            label(offer.title(button), center: frame.midX, font: buttonFont, color: primary ? .white : ink)
        }
    }

    private func pill(_ rect: NSRect, _ radius: CGFloat) -> NSBezierPath {
        NSBezierPath(roundedRect: rect, xRadius: radius, yRadius: radius)
    }

    private func label(_ text: String, center: CGFloat, font: NSFont, color: NSColor) {
        let attrs: [NSAttributedString.Key: Any] = [.font: font, .foregroundColor: color]
        let size = (text as NSString).size(withAttributes: attrs)
        let point = NSPoint(x: center - size.width / 2, y: area.midY - size.height / 2)
        (text as NSString).draw(at: point, withAttributes: attrs)
    }

    private func keycap() {
        let base = pill(NSRect(x: 14, y: 7, width: 31, height: 32), 7.4)
        NSGraphicsContext.saveGraphicsState()
        let shadow = NSShadow()
        shadow.shadowOffset = NSSize(width: 0, height: -1.5)
        shadow.shadowBlurRadius = 3
        shadow.shadowColor = NSColor.black.withAlphaComponent(0.30)
        shadow.set()
        NSColor(srgbRed: 0.78, green: 0.72, blue: 0.62, alpha: 1).setFill()
        base.fill()
        NSGraphicsContext.restoreGraphicsState()
        let warm = NSColor(srgbRed: 0.90, green: 0.85, blue: 0.77, alpha: 1)
        NSGradient(starting: .white, ending: warm.blended(withFraction: 0.31, of: .brown) ?? warm)?
            .draw(in: base, angle: 90)
        let face = pill(NSRect(x: 15, y: 7.5, width: 29, height: 28), 6.7)
        NSGradient(starting: .white, ending: NSColor(srgbRed: 0.94, green: 0.90, blue: 0.83, alpha: 1))?
            .draw(in: face, angle: 90)
        NSColor.white.withAlphaComponent(0.7).setStroke()
        face.lineWidth = 0.7
        face.stroke()
        // Quotes and a text cursor, like the app icon. The cursor has no serifs at this size.
        let blue = NSGradient(starting: NSColor(srgbRed: 0.19, green: 0.54, blue: 1, alpha: 1),
                              ending: NSColor(srgbRed: 0.01, green: 0.23, blue: 0.92, alpha: 1))
        blue?.draw(in: pill(NSRect(x: 36.05, y: 13.6, width: 1.9, height: 15.8), 0.95), angle: 90)
        for x in [21, 28.056] {
            func p(_ dx: CGFloat, _ dy: CGFloat) -> NSPoint { NSPoint(x: x + dx * 0.84, y: 16.2 + dy * 0.84) }
            let quote = NSBezierPath()
            quote.move(to: p(0, 7.8))
            quote.curve(to: p(5.4, 0.5), controlPoint1: p(0, 4), controlPoint2: p(2.2, 1.6))
            quote.curve(to: p(6.4, 2.4), controlPoint1: p(6.6, 0), controlPoint2: p(7.2, 1.7))
            quote.curve(to: p(3.2, 5.8), controlPoint1: p(4.8, 3.3), controlPoint2: p(3.6, 4.2))
            quote.curve(to: p(6.8, 9), controlPoint1: p(5.6, 5.5), controlPoint2: p(6.8, 7))
            quote.curve(to: p(0, 7.8), controlPoint1: p(6.8, 13.8), controlPoint2: p(0, 13.5))
            blue?.draw(in: quote, angle: 90)
        }
    }

    override func draw(_ dirtyRect: NSRect) {
        NSGraphicsContext.saveGraphicsState()
        defer { NSGraphicsContext.restoreGraphicsState() }
        let fit = NSAffineTransform()
        fit.scale(by: CapsuleLayout.scale)
        fit.concat()
        let extra = CapsuleLayout.extra
        let dark = effectiveAppearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
        let ink = dark ? NSColor.white : NSColor(white: 0.075, alpha: 1)
        let blue = dark ? NSColor(srgbRed: 0.19, green: 0.64, blue: 1, alpha: 1)
                        : NSColor(srgbRed: 0.08, green: 0.39, blue: 1, alpha: 1)
        let surface = pill(area.insetBy(dx: 0.5, dy: 0.5), area.height / 2)
        let top = dark ? NSColor(srgbRed: 0.13, green: 0.16, blue: 0.23, alpha: 0.90)
                       : NSColor(white: 1, alpha: 0.80)
        let bottom = dark ? NSColor(srgbRed: 0.055, green: 0.073, blue: 0.12, alpha: 0.94)
                          : NSColor(srgbRed: 0.91, green: 0.92, blue: 0.95, alpha: 0.83)
        NSGradient(starting: top, ending: bottom)?.draw(in: surface, angle: 90)
        (dark ? blue.withAlphaComponent(0.64) : NSColor.white).setStroke()
        surface.lineWidth = 1
        surface.stroke()

        if dirtyRect.minX < 60 * CapsuleLayout.scale {
            keycap()
            ink.withAlphaComponent(0.21).setFill()
            NSRect(x: 53, y: 11, width: 1, height: 24).fill()
        }
        if let offer { draw(offer, ink: ink); return }
        guard let mode else {
            label(message, center: (area.width + 42) / 2, font: messageFont, color: ink)
            return
        }

        label(note ? L("笔记") : mode.capsuleTitle, center: 79 + extra / 2, font: CapsuleLayout.titleFont, color: ink)
        NSColor(srgbRed: 1, green: 0.28, blue: 0.27, alpha: 1).setFill()
        NSBezierPath(ovalIn: NSRect(x: 104 + extra, y: 19.5, width: 7, height: 7)).fill()
        for (i, value) in history.bars.enumerated() {
            let height = (3 + value * 17).rounded()
            let x = 119 + extra + CGFloat(i) * 4.5
            blue.withAlphaComponent(0.72 + 0.28 * value).setFill()
            pill(NSRect(x: x, y: area.midY - height / 2, width: 2.5, height: height), 1.25).fill()
        }
        let orange = dark ? NSColor(srgbRed: 1, green: 0.66, blue: 0.25, alpha: 1) : NSColor(srgbRed: 0.80, green: 0.36, blue: 0, alpha: 1)
        label(elapsed, center: 250 + extra, font: .monospacedDigitSystemFont(ofSize: 15, weight: .semibold), color: ending ? orange : ink)
        let esc = pill(NSRect(x: 285 + extra, y: 13.5, width: 35, height: 19), 5)
        ink.withAlphaComponent(0.78).setStroke()
        esc.lineWidth = 1
        esc.stroke()
        let key = canCancel ? "Esc" : L("菜单")
        let size = (key as NSString).size(withAttributes: [.font: escFont]).width
        // Longer words shrink to stay inside the key outline.
        let font = size > 29 ? NSFont.systemFont(ofSize: escFont.pointSize * 29 / size, weight: .medium) : escFont
        label(key, center: 302.5 + extra, font: font, color: ink)
    }
}
