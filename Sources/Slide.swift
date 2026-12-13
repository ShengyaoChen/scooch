import AppKit

/// Moves several windows together, one step per display refresh.
final class Slide: NSObject {
    struct Move {
        let window: Window
        let from: CGPoint
        let to: CGPoint
        /// Runs one frame late. Apps can apply a move a frame apart; if the pushed window
        /// trails, the mismatch is hidden behind the front one instead of showing as a gap.
        var trails = false
    }

    enum Speed: String, CaseIterable {
        case fast, normal, slow

        var title: String {
            switch self {
            case .fast: "Fast"
            case .normal: "Default"
            case .slow: "Slow"
            }
        }

        var duration: CFTimeInterval {
            switch self {
            case .fast: 0.2
            case .normal: 0.35
            case .slow: 0.6
            }
        }
    }

    static var speed = Speed.normal

    /// Fixed when the slide starts, so changing the speed can't make a running one jump.
    private let duration = Slide.speed.duration

    private let moves: [Move]
    private let screen: NSScreen?
    private let completion: () -> Void
    private let beforeStep: () -> Void
    private var link: CADisplayLink?
    private var startTime: CFTimeInterval?
    private(set) var steps = 0

    /// Steps follow the refresh rate of `screen`.
    init(_ moves: [Move], on screen: NSScreen?, beforeStep: @escaping () -> Void, completion: @escaping () -> Void) {
        self.moves = moves
        self.screen = screen
        self.beforeStep = beforeStep
        self.completion = completion
    }

    func start() {
        guard !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion, let screen = screen ?? NSScreen.main else {
            finish()
            return
        }
        link = screen.displayLink(target: self, selector: #selector(step))
        link?.add(to: .main, forMode: .common)
    }

    /// Jumps to the end.
    func finish() {
        if link != nil { NSLog("Scooch: slide ended after %d steps", steps) }
        stop()
        for m in moves { m.window.setPosition(m.to) }
        completion()
    }

    func stop() {
        link?.invalidate()
        link = nil
    }

    @objc private func step(_ link: CADisplayLink) {
        // Based on when this frame will be shown, so steps are even and a slow app drops
        // frames instead of slowing the slide.
        let now = link.targetTimestamp
        let start = startTime ?? now
        startTime = start
        let t = (now - start) / duration
        guard t < 1 else {
            finish()
            return
        }
        steps += 1
        beforeStep()
        let frame = (link.targetTimestamp - link.timestamp) / duration
        for m in moves {
            let progress = m.trails ? max(0, t - frame) : t
            let eased = (1 - cos(.pi * progress)) / 2 // gentle start and stop, low top speed
            m.window.setPosition(CGPoint(x: (m.from.x + (m.to.x - m.from.x) * eased).rounded(),
                                         y: (m.from.y + (m.to.y - m.from.y) * eased).rounded()))
        }
    }
}

/// Eases a width towards a target that may keep moving, such as a slider being dragged.
final class WidthFollower: NSObject {
    var target: CGFloat
    private var value: CGFloat
    private let apply: (_ old: CGFloat, _ new: CGFloat) -> Void
    private let completion: () -> Void
    private var link: CADisplayLink?
    private var last: CFTimeInterval?
    private var steps = 0, worst: CFTimeInterval = 0
    /// Covers about two thirds of the remaining distance in this time.
    private let lag: CFTimeInterval = 0.06

    init(from value: CGFloat, to target: CGFloat, apply: @escaping (CGFloat, CGFloat) -> Void, completion: @escaping () -> Void) {
        self.value = value
        self.target = target
        self.apply = apply
        self.completion = completion
    }

    func start(on screen: NSScreen?) {
        guard !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion, let screen = screen ?? NSScreen.main else {
            finish()
            return
        }
        link = screen.displayLink(target: self, selector: #selector(step))
        link?.add(to: .main, forMode: .common) // also runs while the menu is open
    }

    func stop() {
        link?.invalidate()
        link = nil
    }

    private func move(to new: CGFloat) {
        let old = value
        value = new
        if old.rounded() != new.rounded() { apply(old.rounded(), new.rounded()) }
    }

    private func finish() {
        if link != nil { NSLog("Scooch: width followed in %d steps, slowest %.0f ms", steps, worst * 1000) }
        stop()
        move(to: target)
        completion()
    }

    @objc private func step(_ link: CADisplayLink) {
        // From the time that passed, so a slow app drops frames instead of falling behind.
        let now = link.targetTimestamp
        let passed = now - (last ?? link.timestamp)
        last = now
        guard abs(target - value) > 0.5 else { finish(); return }
        let began = CACurrentMediaTime()
        move(to: target + (value - target) * exp(-passed / lag))
        steps += 1
        worst = max(worst, CACurrentMediaTime() - began)
    }
}
