import AppKit
import ApplicationServices

/// In order across the screen.
enum Side: Int, CaseIterable { case left, middle, right }

/// Left, middle and right slots on one monitor, each holding an almost full-width window.
/// Two filled slots, any two, are enough.
/// Every monitor, and every Desktop on it, can have its own stage.
/// The windows sit side by side like one long strip of film, wider than the screen: the front
/// window is fully visible and its neighbours are pushed off the edges until only strips show.
/// Clicking a strip slides the film until that window is fully visible.
final class Stage {
    struct Slot {
        let window: Window
        let originalFrame: CGRect
    }

    private(set) var display: Display
    /// The monitor the pair was made on. It goes back there if that was only gone for a while.
    private let home: String
    private var area: CGRect { display.area }
    private(set) var slots: [Side: Slot] = [:]
    private(set) var front: Side = .left
    private(set) var slide: Slide?
    private var follower: WidthFollower?
    var onChange: (() -> Void)?

    private var strip: CGFloat
    /// The size each window ended up with, which may not be the size we asked for.
    private var settledSizes: [CGWindowID: CGSize] = [:]
    /// Apps whose own move animations are switched off until the current slide ends.
    private var pausedApps: Set<pid_t> = []
    private var observers: [AXObserver] = []
    private var activation: NSObjectProtocol?
    private var closeCheck: Timer?
    private var missedChecks = 0

    /// `strip` is the fraction of the area the background window keeps visible.
    init(display: Display, strip: CGFloat) {
        self.display = display
        self.home = display.uuid
        self.strip = strip
    }

    deinit { stopObserving() }

    var isEmpty: Bool { slots.isEmpty }
    var isPaired: Bool { slots.count >= 2 }
    /// The filled slots from left to right.
    var sides: [Side] { Side.allCases.filter { slots[$0] != nil } }
    /// The other filled slots, nearest to the front one first.
    private var othersByDistance: [Side] {
        guard let f = sides.firstIndex(of: front) else { return sides }
        return sides.enumerated().filter { $0.offset != f }.sorted { abs($0.offset - f) < abs($1.offset - f) }.map(\.element)
    }
    /// With three windows and an outer one in front, the one at the opposite end.
    private var farthest: Side? { sides.count == 3 && front != .middle ? othersByDistance.last : nil }
    /// How much of the farthest window shows: a sliver, taken out of its neighbour's strip.
    private var sliver: CGFloat { min(max(area.width * strip / 4, 20), 40).rounded() }
    func side(of id: CGWindowID) -> Side? { slots.first { $0.value.window.id == id }?.key }

    // MARK: Filling and emptying slots

    /// Puts a window in a slot. If it came from this stage's other slot, the two trade places;
    /// otherwise whatever was in the slot goes back to where it used to be.
    func place(_ window: Window, originalFrame: CGRect, on side: Side) {
        let previousSide = self.side(of: window.id)
        let slot = previousSide.flatMap { slots[$0] } ?? Slot(window: window, originalFrame: originalFrame)
        let occupant = slots[side]
        slots[side] = slot
        if let previousSide, previousSide != side {
            slots[previousSide] = occupant
        } else if previousSide == nil, let occupant {
            restore(occupant)
        }
        front = side
        window.focus()
        keepTogether(front: window)
        arrange()
        observe()
        // Once things settle, tidy up, unless macOS tiled the window after all: then it wins.
        DispatchQueue.main.asyncAfter(deadline: .now() + Slide.speed.duration + 0.25) { [weak self] in
            guard let self, self.slide == nil, self.follower == nil else { return }
            self.releaseTiledWindows()
            self.arrange()
        }
        onChange?()
    }

    /// Empties a window's slot without moving it. If it was in front, a neighbour slides fully into view.
    @discardableResult
    func remove(_ id: CGWindowID) -> Slot? {
        guard let side = side(of: id), let slot = slots.removeValue(forKey: side) else { return nil }
        if side == front || slots.count == 1 { front = slots[.middle] != nil ? .middle : sides.first ?? .left }
        settledSizes[id] = nil
        arrange()
        observe()
        onChange?()
        return slot
    }

    /// Empties all slots and puts the windows back where they were.
    func restoreAll() {
        stopFollowing()
        let old = slots.values
        slots = [:]
        settledSizes = [:]
        slide?.stop()
        slide = nil
        stopObserving()
        for slot in old { restore(slot) }
        resumeAppAnimations()
        onChange?()
    }

    /// Puts a window back where it was before it was paired.
    private func restore(_ slot: Slot) {
        var frame = slot.originalFrame
        let reachable = Display.all.contains {
            let visible = $0.area.intersection(frame)
            return !visible.isNull && visible.width >= 100 && visible.height >= 50
        }
        if !reachable { // its monitor has been unplugged
            frame.origin = CGPoint(x: area.midX - frame.width / 2, y: max(area.minY, area.midY - frame.height / 2))
        }
        slot.window.setFrame(frame)
    }

    // MARK: Layout

    static func frame(for side: Side, in area: CGRect, strip: CGFloat) -> CGRect {
        let gap = (area.width * strip).rounded()
        let x: CGFloat = switch side {
        case .left: 0
        case .middle: (gap / 2).rounded()
        case .right: gap
        }
        return CGRect(x: area.minX + x, y: area.minY, width: area.width - gap, height: area.height)
    }

    func setStrip(_ value: CGFloat) {
        guard value != strip else { return }
        let old = frontWidth
        strip = value
        if let follower {
            follower.target = frontWidth
        } else if slide != nil || slots[front] == nil {
            settledSizes = [:]
            arrange()
        } else {
            pauseAppAnimations()
            let new = WidthFollower(from: old, to: frontWidth, apply: { [weak self] in self?.resizeFront(from: $0, to: $1) },
                                    completion: { [weak self] in self?.finishResize() })
            follower = new
            new.start(on: display.screen)
        }
    }

    private var frontWidth: CGFloat { Stage.frame(for: front, in: area, strip: strip).width }

    /// One step of a width change. Only the front window is resized; the others keep their size
    /// and just follow its edges. Each order of moves hides a mismatch behind the front window
    /// or off the screen, where it doesn't show as a gap.
    private func resizeFront(from old: CGFloat, to new: CGFloat) {
        guard let window = slots[front]?.window else { return }
        pauseAppAnimations()
        let x = frontX(width: new)
        func resize() {
            let size = { window.setSize(CGSize(width: new, height: self.area.height)) }
            let move = { if self.front != .left { window.setPosition(CGPoint(x: x, y: self.area.minY)) } }
            if new > old { size(); move() } else { move(); size() }
        }
        func follow() {
            settledSizes[window.id] = CGSize(width: new, height: area.height)
            let targets = positions()
            for side in othersByDistance { if let to = targets[side] { slots[side]?.window.setPosition(to) } }
        }
        if new > old { resize(); follow() } else { follow(); resize() }
    }

    /// The front window has its new width. Now resize the others, with their visible edges
    /// tucked behind the front window meanwhile.
    private func finishResize() {
        follower = nil
        if let window = slots[front]?.window { settledSizes[window.id] = nil; fitSize(window, front) }
        for side in othersByDistance {
            guard let other = slots[side]?.window, let old = other.frame else { continue }
            let shrinking = old.width - frontWidth
            // The farthest window is above its neighbour, so its edge tucks off the screen instead.
            if side.rawValue < front.rawValue, side == farthest ? shrinking < 0 : shrinking > 0 { other.setPosition(CGPoint(x: old.minX + shrinking, y: old.minY)) }
            settledSizes[other.id] = nil
            fitSize(other, side)
            if let to = positions()[side] { other.setPosition(to) }
        }
        arrange() // corrects anything an app refused
    }

    private func stopFollowing() {
        guard let follower else { return }
        follower.stop()
        self.follower = nil
        settledSizes = [:]
    }

    /// Where this pair belongs among the connected monitors, if its own is one of them.
    func ownDisplay(in displays: [Display]) -> Display? {
        displays.first { $0.uuid == home } ?? displays.first { $0.id == display.id }
    }

    /// Moves the pair to another monitor, or refits it after this one changed.
    func move(to display: Display, strip: CGFloat) {
        self.display = display
        self.strip = strip
        settledSizes = [:]
        arrange()
    }

    /// Refits if the Dock, menu bar or resolution changed the usable area.
    private func refitIfAreaChanged() {
        guard slide == nil, follower == nil, NSEvent.pressedMouseButtons & 1 == 0,
              let now = Display.all.first(where: { $0.id == display.id }), now != display else { return }
        move(to: now, strip: strip)
    }

    /// Sizes the windows, then slides them to where they belong.
    func arrange() {
        stopFollowing()
        slide?.stop()
        slide = nil
        pauseAppAnimations()
        for (side, slot) in slots { fitSize(slot.window, side) }
        let targets = positions()
        let moves = slots.compactMap { side, slot -> Slide.Move? in
            guard let from = slot.window.frame?.origin, let to = targets[side],
                  abs(from.x - to.x) > 1 || abs(from.y - to.y) > 1 else { return nil }
            return Slide.Move(window: slot.window, from: from, to: to, trails: side != front)
        }
        guard !moves.isEmpty else { resumeAppAnimations(); return }
        // Checked every step: whatever turned it on may do so again when the app becomes active.
        let new = Slide(moves, on: display.screen, beforeStep: { [weak self] in self?.pauseAppAnimations() }, completion: { [weak self] in
            self?.slide = nil
            self?.resumeAppAnimations()
        })
        slide = new
        new.start()
    }

    func finishSlide() { slide?.finish() }

    private func pauseAppAnimations() {
        for pid in Set(slots.values.map(\.window.pid)) where Window.enhancedUI(of: pid) {
            Window.setEnhancedUI(false, of: pid)
            pausedApps.insert(pid)
        }
    }

    private func resumeAppAnimations() {
        for pid in pausedApps { Window.setEnhancedUI(true, of: pid) }
        pausedApps = []
    }

    private func fitSize(_ w: Window, _ side: Side) {
        let target = Stage.frame(for: side, in: area, strip: strip)
        guard let now = w.frame?.size else { return }
        if let settled = settledSizes[w.id], now.isClose(to: settled) { return }
        if !now.isClose(to: target.size) {
            w.setSize(target.size)
            // Growing can be refused part-way off screen, so try again from the window's own edge.
            if let got = w.frame?.size, !got.isClose(to: target.size) { w.setFrame(target) }
        }
        settledSizes[w.id] = w.frame?.size
    }

    /// Where the front window's left edge goes: against its side of the screen, or centred.
    private func frontX(width: CGFloat) -> CGFloat {
        switch front {
        case .left: area.minX
        case .middle: (area.midX - width / 2).rounded()
        case .right: area.maxX - width
        }
    }

    /// Where each window's top-left corner belongs. Uses real widths, so the windows
    /// still touch when an app refuses the size we asked for.
    private func positions() -> [Side: CGPoint] {
        func width(_ side: Side) -> CGFloat { slots[side].flatMap { settledSizes[$0.window.id]?.width } ?? 0 }
        let sides = sides
        guard let f = sides.firstIndex(of: front) else { return [:] }
        var x = [front: frontX(width: width(front))]
        // At least this much of a neighbour stays visible, and a sliver of one further away.
        let shown = max(area.width * strip / (front == .middle ? 4 : 2), farthest == nil ? 0 : sliver * 2)
        // Never push a window onto a neighbouring monitor: there it stays put, behind the front one,
        // and makes room for the sliver of one further away.
        let room = farthest == nil ? 0 : sliver
        let tuckRight = display.hasNeighbour(on: .right), tuckLeft = display.hasNeighbour(on: .left)
        for i in sides.indices.dropFirst(f + 1) {
            let before = sides[i - 1], touching = x[before]! + width(before)
            x[sides[i]] = tuckRight ? area.maxX - width(sides[i]) - (i == f + 1 ? room : 0)
                : i == f + 1 ? min(touching, area.maxX - shown) : area.maxX - sliver
        }
        for i in sides.indices.prefix(f).reversed() {
            let touching = x[sides[i + 1]]!
            x[sides[i]] = tuckLeft ? area.minX + (i == f - 1 ? room : 0)
                : (i == f - 1 ? max(touching, area.minX + shown) : area.minX + sliver) - width(sides[i])
        }
        return x.mapValues { CGPoint(x: $0, y: area.minY) }
    }

    /// The windows behind the front one, topmost first. The farthest goes above its neighbour,
    /// which would cover its sliver, except next to another monitor: there they don't overlap that way.
    private var othersByStacking: [Side] {
        guard let farthest, !display.hasNeighbour(on: farthest) else { return othersByDistance }
        return othersByDistance.reversed()
    }

    /// Keeps our windows stacked right behind `front`, in order: lifts them if an unrelated
    /// window is covering one, or if they are in the wrong order.
    private func keepTogether(front window: Window) {
        guard side(of: window.id) == front else { return }
        let stack = StackEntry.current()
        // Ones missing from the stack are minimized or on another Desktop.
        let others = othersByStacking.compactMap { side in slots[side]?.window }.filter { w in stack.contains { $0.id == w.id } }
        let ours = Set(others.map(\.id))
        var lowestCovered: Int?
        for (n, w) in others.enumerated() {
            let i = stack.firstIndex { $0.id == w.id }!
            // With the middle in front, left and right don't overlap, so their order doesn't matter.
            let allowed = (front == .middle ? ours : Set(others[..<n].map(\.id))).union([window.id])
            if stack[..<i].contains(where: {
                !allowed.contains($0.id) && (ours.contains($0.id) || $0.frame.intersects(stack[i].frame))
            }) { lowestCovered = n }
        }
        guard let lowestCovered else { return }
        for w in others[...lowestCovered].reversed() { w.raise() }
        window.focus()
    }

    /// Slides to whichever of the windows has focus. While the mouse is down this waits
    /// (DragPairing calls again on release), so a window never moves mid-click or mid-drag.
    func followFocus() {
        guard NSEvent.pressedMouseButtons & 1 == 0 else { return }
        releaseTiledWindows()
        guard isPaired,
              let w = Window.focused, let side = side(of: w.id) else { return }
        let changed = side != front
        front = side
        keepTogether(front: w)
        guard changed else { return }
        onChange?() // before the slide, so it doesn't cost a frame
        arrange()
    }

    // MARK: Observing

    private func observe() {
        stopObserving()
        guard !slots.isEmpty else { return }
        activation = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didActivateApplicationNotification, object: nil, queue: .main
        ) { [weak self] _ in self?.followFocus() }

        let callback: AXObserverCallback = { _, _, name, context in
            let stage = Unmanaged<Stage>.fromOpaque(context!).takeUnretainedValue()
            // Deferred: handling this can release the observer that is calling us.
            DispatchQueue.main.async { [weak stage] in
                if name as String == kAXUIElementDestroyedNotification {
                    stage?.removeDestroyedWindows()
                } else {
                    stage?.followFocus()
                }
            }
        }
        let context = Unmanaged.passUnretained(self).toOpaque()
        for w in slots.values.map(\.window) {
            var observer: AXObserver?
            guard AXObserverCreate(w.pid, callback, &observer) == .success, let observer else { continue }
            AXObserverAddNotification(observer, w.element, kAXUIElementDestroyedNotification as CFString, context)
            AXObserverAddNotification(observer, AXUIElementCreateApplication(w.pid),
                                      kAXFocusedWindowChangedNotification as CFString, context)
            CFRunLoopAddSource(CFRunLoopGetMain(), AXObserverGetRunLoopSource(observer), .commonModes)
            observers.append(observer)
        }

        let timer = Timer(timeInterval: 1, repeats: true) { [weak self] _ in 
            self?.releaseTiledWindows()
            self?.refitIfAreaChanged()
            self?.checkForClosedWindow()
        }
        RunLoop.main.add(timer, forMode: .common)
        closeCheck = timer
    }

    private func stopObserving() {
        if let activation { NSWorkspace.shared.notificationCenter.removeObserver(activation) }
        activation = nil
        for o in observers {
            CFRunLoopRemoveSource(CFRunLoopGetMain(), AXObserverGetRunLoopSource(o), .commonModes)
        }
        observers = []
        closeCheck?.invalidate()
        closeCheck = nil
        missedChecks = 0
    }

    /// If macOS tiled one of our windows (shortcut, menu, green button), let go of it as it is.
    func releaseTiledWindows() {
        guard slide == nil, follower == nil, NSEvent.pressedMouseButtons & 1 == 0 else { return }
        // Read afresh: the Dock may have appeared or gone since the pair was made.
        let usable = Display.all.first { $0.id == display.id }?.area ?? area
        for w in slots.values.map(\.window) {
            guard let f = w.frame, let settled = settledSizes[w.id], !f.size.isClose(to: settled),
                  MacTiling.isTile(f, in: usable) else { continue }
            NSLog("Scooch: released a window tiled by macOS")
            remove(w.id)
        }
    }

    private func removeDestroyedWindows() {
        for w in slots.values.map(\.window) where w.frame == nil { remove(w.id) }
    }

    /// Many apps hide a closed window instead of destroying it, and a quit app may send nothing.
    /// If one window is on screen and another is neither listed by its app nor hidden
    /// with it, that one was closed or moved to another Desktop. Two checks in a row rule
    /// out glitches while switching Desktops.
    private func checkForClosedWindow() {
        guard isPaired else { return }
        let onScreen = Set(StackEntry.current().map(\.id))
        let windows = sides.compactMap { slots[$0]?.window }
        let closed = !windows.contains { onScreen.contains($0.id) } ? nil : windows.first { w in
            !onScreen.contains(w.id)
                && NSRunningApplication(processIdentifier: w.pid)?.isHidden != true
                && !w.isMinimized && !Window.all(of: w.pid).contains(w)
        }
        missedChecks = closed == nil ? 0 : missedChecks + 1
        if let closed, missedChecks >= 2, let slot = remove(closed.id), closed.frame != nil {
            NSLog("Scooch: released a window that was closed or moved to another Desktop")
            // Still exists, so don't leave it mostly off screen on the other Desktop.
            restore(slot)
        }
    }
}

extension CGSize {
    func isClose(to s: CGSize) -> Bool { abs(width - s.width) <= 1 && abs(height - s.height) <= 1 }
}
