import AppKit

final class ListeningPanel: NSPanel {
    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }
}

/// The floating capsule. It can be dragged but never becomes key or activates Sayfall.
final class HUD: NSObject {
    let panel = ListeningPanel(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel],
                               backing: .buffered, defer: false)
    let hintPanel = ListeningPanel(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel],
                                   backing: .buffered, defer: false)
    let capsule = CapsuleView()
    /// Replaced in tests, where the active display must not matter.
    var anchor: (Destination) -> (screen: NSScreen?, caret: CGRect?, field: CGRect?) = { $0.hudAnchor() }
    private let hintView = HintView()
    private let positions: CapsulePositions
    private var refresh: Timer?
    private var hide: Timer?
    private var screenID: NSNumber?
    private var caret: CGRect?
    private var field: CGRect?
    private var raised = false
    private var width = CapsuleLayout.width
    private var dragStart: NSPoint?
    private var hideAfterDrag = false

    init(defaults: UserDefaults = .standard) {
        positions = CapsulePositions(defaults: defaults)
        super.init()
        for window in [panel, hintPanel] {
            window.isOpaque = false
            window.backgroundColor = .clear
            window.hasShadow = true
            window.level = .floating
            window.hidesOnDeactivate = false
            // With a Dock icon the user can hide the app. Dictation still needs the capsule.
            window.canHide = false
            window.isExcludedFromWindowsMenu = true
            window.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle]
        }
        panel.ignoresMouseEvents = false
        hintPanel.ignoresMouseEvents = true
        let glass = NSVisualEffectView()
        glass.material = .popover
        glass.blendingMode = .behindWindow
        glass.state = .active
        // A layer corner radius clips only the content. The system would still outline and shade
        // the window as a rectangle, which shows as a thin frame in dark mode.
        glass.maskImage = Self.capsuleMask
        panel.contentView = glass
        capsule.autoresizingMask = [.width, .height]
        hintPanel.contentView = hintView
        for view in [capsule, hintView] {
            view.setAccessibilityElement(true)
            view.setAccessibilityRole(.staticText)
        }
        glass.addSubview(capsule)
        capsule.onDrag = { [weak self] in self?.drag($0) }
        NotificationCenter.default.addObserver(self, selector: #selector(displayChanged),
            name: NSApplication.didChangeScreenParametersNotification, object: nil)
    }

    private static let capsuleMask: NSImage = {
        let radius = CapsuleLayout.height / 2
        let image = NSImage(size: NSSize(width: CapsuleLayout.height + 1, height: CapsuleLayout.height), flipped: false) {
            NSColor.black.setFill()
            NSBezierPath(roundedRect: $0, xRadius: radius, yRadius: radius).fill()
            return true
        }
        image.capInsets = NSEdgeInsets(top: 0, left: radius, bottom: 0, right: radius)
        image.resizingMode = .stretch
        return image
    }()

    private func id(_ screen: NSScreen) -> NSNumber? {
        screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber
    }

    // Display numbers can change after a restart or reconnect. The UUID stays with the display.
    private func displayKey(_ screen: NSScreen) -> String? {
        guard let number = id(screen),
              let uuid = CGDisplayCreateUUIDFromDisplayID(number.uint32Value)?.takeRetainedValue() else { return nil }
        return CFUUIDCreateString(nil, uuid) as String
    }

    private var screen: NSScreen? {
        let screens = NSScreen.screens
        return screens.first { id($0) == screenID }
            ?? screens.first { $0.frame.contains(NSEvent.mouseLocation) } ?? NSScreen.main
    }

    @objc private func displayChanged() {
        if panel.isVisible { position() }
    }

    private func position() {
        guard let screen else { return }
        if id(screen) != screenID { caret = nil; field = nil }
        screenID = id(screen)
        var frame: NSRect
        if dragStart != nil {
            // Recording can end during a drag. Resize in place and stay under the pointer.
            frame = NSRect(x: panel.frame.midX - width / 2, y: panel.frame.minY, width: width, height: CapsuleLayout.height)
        } else {
            let saved = displayKey(screen).flatMap(positions.load).map {
                NSPoint(x: screen.frame.minX + $0.x, y: screen.frame.minY + $0.y)
            }
            frame = CapsuleLayout.frame(width: width, visible: screen.visibleFrame, field: field,
                                        avoiding: caret, raised: raised, saved: saved)
        }
        frame.origin.x.round()
        panel.setFrame(frame, display: false)
        capsule.frame = NSRect(origin: .zero, size: frame.size)
        panel.invalidateShadow()
        placeHint()
    }

    private func placeHint() {
        guard !hintView.text.isEmpty, let screen else { hintPanel.orderOut(nil); return }
        hintPanel.setFrame(CapsuleLayout.hintFrame(width: hintView.fittingWidth, capsule: panel.frame,
                                                   visible: screen.visibleFrame), display: true)
        hintPanel.orderFrontRegardless()
    }

    private func drag(_ event: CapsuleView.Drag) {
        switch event {
        case .began:
            dragStart = panel.frame.origin
            NSCursor.closedHand.push()
        case .moved(let offset):
            guard let dragStart else { return }
            panel.setFrameOrigin(NSPoint(x: dragStart.x + offset.width, y: dragStart.y + offset.height))
            placeHint()
        case .ended:
            guard dragStart != nil else { return }
            endDrag()
            let center = NSPoint(x: panel.frame.midX, y: panel.frame.midY)
            if let target = NSScreen.screens.first(where: { $0.frame.contains(center) }) ?? screen {
                screenID = id(target)
                if let key = displayKey(target) {
                    positions.save(NSPoint(x: center.x - target.frame.minX, y: panel.frame.minY - target.frame.minY), for: key)
                }
            }
            if hideAfterDrag { hideNow() } else { position() }
        case .reset:
            if let screen, let key = displayKey(screen) { positions.save(nil, for: key) }
            position()
        }
    }

    private func endDrag() {
        if dragStart != nil { NSCursor.pop() }
        dragStart = nil
    }

    /// `searching`: the input is not known yet, so stay clear of the bottom of the screen.
    func record(mode: InputMode, note: Bool = false, target: Destination, searching: Bool, escape: Bool, instruction: String,
                limit: TimeInterval, level: @escaping () -> Float?) {
        stopTimers()
        let start = ProcessInfo.processInfo.systemUptime
        raised = searching
        hintView.text = ""
        locate(target)
        width = CapsuleLayout.width
        capsule.toolTip = L("拖动可移动，双击恢复自动位置")
        capsule.start(mode: mode, note: note, escape: escape, instruction: instruction)
        position()
        panel.orderFrontRegardless()
        let ticker = Timer(timeInterval: 0.05, repeats: true) { [weak self] _ in
            guard let self, let peak = level() else { return }
            self.capsule.advance(peak: peak, seconds: ProcessInfo.processInfo.systemUptime - start, limit: limit)
        }
        refresh = ticker
        RunLoop.main.add(ticker, forMode: .common)
    }

    private func locate(_ target: Destination) {
        let anchor = anchor(target)
        screenID = anchor.screen.flatMap(id)
        caret = anchor.caret
        field = anchor.field
    }

    /// The input appeared shortly after recording began. Move only if the capsule covers it.
    func found(_ target: Destination, mode: InputMode) {
        locate(target)
        capsule.change(mode: mode)
        position()
    }

    func hint(_ text: String) {
        hintView.text = text
        placeHint()
        NSAccessibility.post(element: panel, notification: .announcementRequested,
                             userInfo: [.announcement: text, .priority: NSAccessibilityPriorityLevel.high.rawValue])
    }

    private func stopTimers() {
        hide?.invalidate()
        hide = nil
        refresh?.invalidate()
        refresh = nil
        hideAfterDrag = false
    }

    /// Hides now, or as soon as the user lets go of the capsule.
    func dismiss() {
        if dragStart != nil { hideAfterDrag = true } else { hideNow() }
    }

    func hideNow() {
        stopTimers()
        endDrag()
        hintView.text = ""
        hintPanel.orderOut(nil)
        panel.orderOut(nil)
        screenID = nil
        caret = nil
        field = nil
        raised = false
    }

    /// Asks without taking the focus. `target`: the field to stay clear of, or nil to stay in place.
    func show(_ offer: CapsuleOffer, near target: Destination?, duration: TimeInterval, onEnd: @escaping () -> Void) {
        stopTimers()
        hintView.text = ""
        if let target { locate(target) }
        capsule.toolTip = nil
        width = capsule.show(offer)
        position()
        capsule.window?.invalidateCursorRects(for: capsule)
        panel.orderFrontRegardless()
        NSAccessibility.post(element: panel, notification: .announcementRequested,
                             userInfo: [.announcement: offer.spoken, .priority: NSAccessibilityPriorityLevel.medium.rawValue])
        let timer = Timer(timeInterval: duration, repeats: false) { [weak self] _ in
            self?.dismiss()
            onEnd()
        }
        hide = timer
        RunLoop.main.add(timer, forMode: .common)
    }

    func show(_ message: String, duration: TimeInterval? = nil) {
        stopTimers()
        hintView.text = ""
        width = capsule.status(message)
        position()
        panel.orderFrontRegardless()
        if let duration {
            let timer = Timer(timeInterval: duration, repeats: false) { [weak self] _ in
                self?.dismiss()
            }
            hide = timer
            RunLoop.main.add(timer, forMode: .common)
        }
    }
}
