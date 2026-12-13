// Pairs two windows of its own and swaps them at three widths. Run with ./test.sh
import AppKit

setvbuf(stdout, nil, _IONBF, 0)
let app = NSApplication.shared
app.setActivationPolicy(.regular)

func settle(_ t: TimeInterval) { RunLoop.main.run(until: Date().addingTimeInterval(t)) }
func make(_ title: String, _ color: NSColor, _ x: CGFloat) -> NSWindow {
    let w = NSWindow(contentRect: NSRect(x: x, y: 300, width: 400, height: 300),
                     styleMask: [.titled, .closable, .resizable], backing: .buffered, defer: false)
    w.title = title
    w.backgroundColor = color
    w.isReleasedWhenClosed = false
    w.makeKeyAndOrderFront(nil)
    return w
}
func frame(_ w: NSWindow) -> CGRect {
    Window.all(of: getpid()).first { $0.id == CGWindowID(w.windowNumber) }?.frame ?? .null
}

// A timer, not DispatchQueue.main.async: inside a main-queue block the queue can't drain,
// so Scooch's own async callbacks would never run.
Timer.scheduledTimer(withTimeInterval: 0.1, repeats: false) { _ in
    for _ in 0..<20 where !app.isActive { app.activate(ignoringOtherApps: true); settle(0.3) }
    guard app.isActive else { print("SKIPPED: another app is in use"); exit(3) }

    let a = make("A", .systemBlue, 200), b = make("B", .systemOrange, 800)
    settle(0.5)
    let display = Display.all[0], area = display.area
    let stage = Stage(display: display, strip: 0.1)
    for (w, side) in [(a, Side.left), (b, .right)] {
        let window = Window.all(of: getpid()).first { $0.id == CGWindowID(w.windowNumber) }!
        stage.place(window, originalFrame: window.frame!, on: side)
        settle(1)
    }

    var failed = false
    for percent in [51, 75, 99] {
        let width = (area.width * CGFloat(percent) / 100).rounded()
        stage.setStrip(CGFloat(100 - percent) / 100)
        settle(0.8)
        a.makeKeyAndOrderFront(nil); settle(0.8)
        let aFront = abs(frame(a).minX - area.minX) <= 2 && abs(frame(a).width - width) <= 2
            && abs(frame(b).minX - frame(a).maxX) <= 2
        b.makeKeyAndOrderFront(nil); settle(0.8)
        let bFront = abs(frame(b).maxX - area.maxX) <= 2 && abs(frame(b).width - width) <= 2
            && abs(frame(a).maxX - frame(b).minX) <= 2
        print(aFront && bFront ? "PASS" : "FAIL", "\(percent)%")
        if !(aFront && bFront) { failed = true }
    }
    print(failed ? "FAILED" : "ALL PASSED")
    exit(failed ? 1 : 0)
}
app.run()
