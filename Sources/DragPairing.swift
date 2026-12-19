import AppKit

/// Turns window drags into pairs: dropping a window in the top-left, top-middle or top-right
/// zone puts it in that slot, and dragging it back out frees it. With Command held, the window
/// gets the same size and place, but isn't paired.
/// All points use the Accessibility coordinate space (origin top-left of the primary display).
final class DragPairing {
    /// Each zone is this fraction of the screen's width.
    static let zoneWidth: CGFloat = 0.2
    /// And these fractions of its height. The middle zone is shorter, because windows are often just moved around there.
    static let cornerZoneHeight: CGFloat = 0.15
    static let middleZoneHeight: CGFloat = 0.1
    /// Shorter drags are treated as clicks with a shaky hand.
    private let minimumDrag: CGFloat = 40

    private(set) var stages: [Stage] = []
    var onChange: (() -> Void)?
    /// The fraction of each monitor the background window keeps visible.
    private let strip: (Display) -> CGFloat

    private struct Drag {
        let id: CGWindowID
        let pid: pid_t
        var startFrame: CGRect
        var startPoint: CGPoint
        /// Pressed while its window was sliding, so `startFrame` can't be compared with yet.
        var pressedMidSlide: Bool
        var isMove = false
    }
    private var drag: Drag?
    private let preview = DropPreview()
    /// macOS's tiling settings, read again at each mouse press. Tests replace `readTiling`.
    private var tiling = MacTiling()
    var readTiling: () -> MacTiling = MacTiling.current
    var optionDown: () -> Bool = { NSEvent.modifierFlags.contains(.option) }
    var commandDown: () -> Bool = { NSEvent.modifierFlags.contains(.command) }
    private var monitor: Any?
    private var displayObserver: NSObjectProtocol?
    private var displayUpdate: DispatchWorkItem?

    init(strip: @escaping (Display) -> CGFloat) { self.strip = strip }

    /// Call after the width setting of any monitor changed.
    func widthChanged() { stages.forEach { $0.setStrip(strip($0.display)) } }

    func start() {
        watchDisplays()
        monitor = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .leftMouseDragged, .leftMouseUp]) {
            [weak self] event in
            guard let self, let point = event.cgEvent?.location else { return }
            switch event.type {
            case .leftMouseDown: self.mouseDown(at: point)
            case .leftMouseDragged: self.mouseDragged(to: point)
            default: self.mouseUp(at: point)
            }
        }
    }

    // MARK: Monitors coming and going

    func watchDisplays() {
        displayObserver = NotificationCenter.default.addObserver(
            forName: NSApplication.didChangeScreenParametersNotification, object: nil, queue: .main
        ) { [weak self] _ in
            // Several arrive in a row, and macOS moves windows around meanwhile. Wait for it to finish.
            self?.displayUpdate?.cancel()
            let update = DispatchWorkItem { [weak self] in self?.displaysChanged() }
            self?.displayUpdate = update
            DispatchQueue.main.asyncAfter(deadline: .now() + 1, execute: update)
        }
    }

    private func displaysChanged() {
        let displays = Display.all
        for stage in stages {
            if let own = stage.ownDisplay(in: displays) {
                stage.move(to: own, strip: strip(own)) // even if unchanged: a new neighbour affects where windows can go
            } else if let main = displays.first, stage.isPaired, visibleStage(on: main) == nil {
                stage.move(to: main, strip: strip(main)) // its monitor is gone, so keep the pair together here
            } else {
                stage.restoreAll()
            }
        }
        cleanUp()
    }

    func restoreAll() {
        for stage in stages { stage.restoreAll() }
        stages = []
        onChange?()
    }

    /// Puts the frontmost window of each named app on the main display in a slot, without dragging.
    func pair(_ names: [(String, Side)]) {
        guard let display = Display.all.first else { return }
        let stage = visibleStage(on: display) ?? addStage(on: display)
        let stack = StackEntry.current()
        for (name, side) in names {
            for entry in stack where NSRunningApplication(processIdentifier: entry.pid)?.localizedName == name {
                guard let w = Window.all(of: entry.pid).first(where: { $0.id == entry.id }), w.isStandard else { continue }
                stage.place(w, originalFrame: entry.frame, on: side)
                break
            }
        }
        cleanUp()
    }

    // MARK: Following the mouse

    func mouseDown(at point: CGPoint) {
        preview.hide()
        tiling = readTiling()
        // Don't interrupt a running slide here. For a quick tap this event can arrive after the
        // slide that the same tap started, and a double-click always presses again mid-slide.
        drag = StackEntry.current().first { $0.frame.contains(point) }.map { entry in
            Drag(id: entry.id, pid: entry.pid, startFrame: entry.frame, startPoint: point,
                 pressedMidSlide: stages.contains { $0.slide != nil && $0.side(of: entry.id) != nil })
        }
    }

    func mouseDragged(to point: CGPoint) {
        guard drag != nil else { return }
        let target = commandDown() ? snapTarget(at: point) : macOSClaims(point) ? nil : dropTarget(at: point)
        if let (side, display) = target, isMovingWindow(to: point) {
            preview.show(Stage.frame(for: side, in: display.area, strip: strip(display)))
        } else {
            preview.hide()
        }
    }

    func mouseUp(at point: CGPoint) {
        preview.hide()
        guard let drag else { followFocusSoon(); return }
        let moved = isMovingWindow(to: point)
        let pressedOnly = hypot(point.x - drag.startPoint.x, point.y - drag.startPoint.y) <= 3
        let snap = moved && commandDown() ? snapTarget(at: point) : nil
        let claimed = snap == nil && macOSClaims(point)
        let target = moved && !claimed ? dropTarget(at: point) : nil
        self.drag = nil
        if moved {
            NSLog("Scooch: window dragged to %@, %@", NSStringFromPoint(point),
                  snap.map { "\($0.0) without pairing" } ?? (claimed ? "left to macOS" : target.map { "\($0.0) slot" } ?? "no slot"))
        }
        let current = stages.first { $0.side(of: drag.id) != nil }
        // Let the app finish its own drag handling before moving its window.
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) { [weak self] in
            guard let self else { return }
            if !moved {
                self.stages.forEach { $0.followFocus() }
                // Undo a nudge. Not after a plain click: that may have been a macOS tiling command.
                if let current, current.slide == nil, !pressedOnly { current.arrange() }
            } else if let (side, display) = snap {
                current?.remove(drag.id)
                self.cleanUp()
                self.snap(drag, to: side, of: display)
            } else if claimed {
                // macOS is tiling this window. Let go of it and don't touch its size.
                current?.remove(drag.id)
                self.cleanUp()
            } else if let (side, display) = target {
                self.drop(drag, on: side, of: display, from: current)
            } else if let current {
                self.pullOut(drag, from: current, at: point)
            }
        }
    }

    private func followFocusSoon() {
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) { [weak self] in
            self?.stages.forEach { $0.followFocus() }
        }
    }

    private func macOSClaims(_ point: CGPoint) -> Bool {
        guard let display = Display.at(point) else { return false }
        return tiling.claims(point, screen: display.full, area: display.area, optionDown: optionDown())
    }

    /// Where a window dropped with Command held would go: the usual zones, plus the side edges all the way down.
    private func snapTarget(at point: CGPoint) -> (Side, Display)? {
        if let target = dropTarget(at: point) { return target }
        guard let display = Display.at(point) else { return nil }
        if point.x <= display.full.minX + MacTiling.edgeMargin { return (.left, display) }
        if point.x >= display.full.maxX - MacTiling.edgeMargin { return (.right, display) }
        return nil
    }

    /// Where the dragged window would go if dropped now. Either the pointer is in a zone,
    /// or the window has been pushed well past the side of the screen near the top: a wide window
    /// held by the middle of its title bar gets there long before the pointer does.
    private func dropTarget(at point: CGPoint) -> (Side, Display)? {
        if let zone = DragPairing.zone(at: point) { return zone }
        guard let display = Display.at(point) else { return nil }
        let full = display.full
        let inMiddle = point.y <= full.minY + full.height * DragPairing.middleZoneHeight
            && abs(point.x - full.midX) <= full.width * DragPairing.zoneWidth / 2
        let middle: (Side, Display)? = inMiddle ? (.middle, display) : nil
        guard let drag,
              point.y <= display.full.minY + display.full.height * DragPairing.cornerZoneHeight,
              let frame = StackEntry.current().first(where: { $0.id == drag.id })?.frame else { return middle }
        // Held near one end, the pointer says more about where the window should go than its edges.
        if inMiddle, abs(frame.midX - point.x) > frame.width / 4 { return middle }
        func overshoot(_ side: Side) -> CGFloat {
            if display.hasNeighbour(on: side) { return 0 } // it's on its way to that monitor
            return side == .left ? display.full.minX - frame.minX : frame.maxX - display.full.maxX
        }
        let side: Side = overshoot(.left) >= overshoot(.right) ? .left : .right
        return overshoot(side) >= display.full.width * 0.05 ? (side, display) : middle
    }

    /// Which corner zone a point is in, and on which monitor.
    static func zone(at point: CGPoint) -> (Side, Display)? {
        guard let display = Display.at(point) else { return nil }
        let full = display.full
        guard point.y <= full.minY + full.height * cornerZoneHeight else { return nil }
        if point.x <= full.minX + full.width * zoneWidth { return (.left, display) }
        if point.x >= full.maxX - full.width * zoneWidth { return (.right, display) }
        return nil
    }

    /// True once the pressed window itself is travelling, as opposed to being resized,
    /// or the mouse selecting text or dragging something inside it.
    private func isMovingWindow(to point: CGPoint) -> Bool {
        guard let d = drag else { return false }
        guard hypot(point.x - d.startPoint.x, point.y - d.startPoint.y) >= minimumDrag else { return false }
        if d.isMove { return true }
        if d.pressedMidSlide {
            // A real drag after all: end the slide and measure from here.
            stages.first { $0.side(of: d.id) != nil }?.finishSlide()
        }
        guard let now = StackEntry.current().first(where: { $0.id == d.id })?.frame else { return false }
        if d.pressedMidSlide {
            drag?.startFrame = now
            drag?.startPoint = point
            drag?.pressedMidSlide = false
            return false
        }
        func changed(_ a: CGFloat, _ b: CGFloat) -> Bool { abs(a - b) > 3 }
        // A resize leaves the opposite edge where it was.
        let moved = (changed(now.minX, d.startFrame.minX) && changed(now.maxX, d.startFrame.maxX))
            || (changed(now.minY, d.startFrame.minY) && changed(now.maxY, d.startFrame.maxY))
        drag?.isMove = moved
        return moved
    }

    // MARK: Dropping

    private func drop(_ drag: Drag, on side: Side, of display: Display, from current: Stage?) {
        guard let window = Window.all(of: drag.pid).first(where: { $0.id == drag.id }), window.isStandard
        else { return }
        let stage = visibleStage(on: display) ?? addStage(on: display)
        var original = drag.startFrame
        if let current, current !== stage, let slot = current.remove(drag.id) { original = slot.originalFrame }
        stage.place(window, originalFrame: original, on: side)
        cleanUp()
    }

    /// Gives a window the size and place of a front window, without pairing it.
    private func snap(_ drag: Drag, to side: Side, of display: Display) {
        guard let window = Window.all(of: drag.pid).first(where: { $0.id == drag.id }), window.isStandard
        else { return }
        let target = Stage.frame(for: side, in: display.area, strip: strip(display))
        let animates = Window.enhancedUI(of: drag.pid)
        if animates { Window.setEnhancedUI(false, of: drag.pid) }
        window.focus() // dragging with Command leaves a background window behind the others
        var settled: CGRect?
        // macOS may tile the window on the same drop, a moment later. Keep ours for a second.
        func keep(_ checks: Int) {
            // A new press means someone wants to move it, but not before it has been placed once.
            guard checks > 0, settled == nil || NSEvent.pressedMouseButtons & 1 == 0, let now = window.frame else {
                if animates { Window.setEnhancedUI(true, of: drag.pid) }
                return
            }
            if now != settled {
                window.setFrame(target)
                // An app can refuse the size. Still line up with the right edge of the screen.
                if side == .right, let got = window.frame, abs(got.maxX - target.maxX) > 1 {
                    window.setPosition(CGPoint(x: target.maxX - got.width, y: target.minY))
                }
                settled = window.frame
            }
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) { keep(checks - 1) }
        }
        keep(20)
    }

    /// Frees a window that was dragged out of its slot, giving it back its old size under the cursor.
    private func pullOut(_ drag: Drag, from stage: Stage, at point: CGPoint) {
        guard let slot = stage.remove(drag.id) else { return }
        cleanUp()
        guard let now = slot.window.frame, now.width > 0 else { return }
        let grip = min(max((point.x - now.minX) / now.width, 0), 1)
        let size = slot.originalFrame.size
        slot.window.setFrame(CGRect(x: point.x - size.width * grip, y: now.minY,
                                    width: size.width, height: size.height))
    }

    /// The stage in use on this monitor's current Desktop. Ones on other Desktops are left alone.
    private func visibleStage(on display: Display) -> Stage? {
        let onScreen = Set(StackEntry.current().map(\.id))
        return stages.first { $0.display.id == display.id && $0.slots.values.contains { onScreen.contains($0.window.id) } }
    }

    /// A pair that can be seen right now, for the menu bar icon.
    var visiblePair: Stage? {
        let onScreen = Set(StackEntry.current().map(\.id))
        return stages.first { $0.isPaired && $0.slots.values.contains { onScreen.contains($0.window.id) } }
    }

    private func addStage(on display: Display) -> Stage {
        let stage = Stage(display: display, strip: strip(display))
        stage.onChange = { [weak self] in self?.onChange?() }
        stages.append(stage)
        return stage
    }

    private func cleanUp() {
        stages.removeAll(where: \.isEmpty)
        onChange?()
    }
}

/// Translucent outline showing where a dragged window will land.
final class DropPreview {
    private var panel: NSPanel?
    var isVisible: Bool { panel?.isVisible ?? false }

    func show(_ rect: CGRect) {
        let panel = self.panel ?? makePanel()
        self.panel = panel
        let frame = Screen.flip(rect)
        if panel.frame != frame { panel.setFrame(frame, display: true) }
        if !panel.isVisible { panel.orderFrontRegardless() }
    }

    func hide() { panel?.orderOut(nil) }

    private func makePanel() -> NSPanel {
        let p = NSPanel(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        p.level = .floating
        p.isOpaque = false
        p.backgroundColor = .clear
        p.ignoresMouseEvents = true
        p.hidesOnDeactivate = false
        p.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        let box = NSBox()
        box.boxType = .custom
        box.cornerRadius = 14
        box.borderWidth = 2
        box.borderColor = .controlAccentColor
        box.fillColor = .controlAccentColor.withAlphaComponent(0.2)
        p.contentView = box
        return p
    }
}
