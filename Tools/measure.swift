// Measures how smoothly a real pair slides: swaps the two apps a few times and samples
// where the window server actually has each window. Needs no permissions.
// Usage: swift Tools/measure.swift "Claude" "Google Chrome"
import AppKit

let names = Array(CommandLine.arguments.dropFirst())
guard names.count == 2 else { print("need two app names"); exit(1) }
func list() -> [[String: Any]] {
    CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]] ?? []
}
func biggest(_ owner: String) -> (id: CGWindowID, pid: pid_t)? {
    list().filter { $0[kCGWindowOwnerName as String] as? String == owner && $0[kCGWindowLayer as String] as? Int == 0 }
        .max { width($0) < width($1) }.map { ($0[kCGWindowNumber as String] as! CGWindowID, $0[kCGWindowOwnerPID as String] as! pid_t) }
}
func bounds(_ w: [String: Any]) -> CGRect { CGRect(dictionaryRepresentation: w[kCGWindowBounds as String] as! NSDictionary)! }
func width(_ w: [String: Any]) -> CGFloat { bounds(w).width }
guard let a = biggest(names[0]), let b = biggest(names[1]) else { print("windows not found"); exit(1) }
let ids = [a.id, b.id].map { UnsafeRawPointer(bitPattern: UInt($0)) }
let wanted: CFArray = ids.withUnsafeBufferPointer {
    CFArrayCreate(nil, UnsafeMutablePointer(mutating: $0.baseAddress!), 2, nil)
}
func frames() -> [CGWindowID: CGRect] {
    var out: [CGWindowID: CGRect] = [:]
    for w in CGWindowListCreateDescriptionFromArray(wanted) as? [[String: Any]] ?? [] {
        out[w[kCGWindowNumber as String] as! CGWindowID] = bounds(w)
    }
    return out
}
func pct(_ xs: [Double], _ p: Double) -> Double { xs.isEmpty ? 0 : xs.sorted()[min(xs.count - 1, Int(Double(xs.count) * p))] }

for _ in 0..<6 {
    let frontPID = NSWorkspace.shared.frontmostApplication?.processIdentifier
    let target = frontPID == a.pid ? b : a
    let app = NSRunningApplication(processIdentifier: target.pid)!
    let config = NSWorkspace.OpenConfiguration()
    NSWorkspace.shared.openApplication(at: app.bundleURL!, configuration: config)
    var last: [CGWindowID: CGFloat] = [:], when: [CGWindowID: Double] = [:]
    var intervals: [CGWindowID: [Double]] = [a.id: [], b.id: []], seams: [Double] = [], samples = 0
    let t0 = CACurrentMediaTime()
    while CACurrentMediaTime() - t0 < 1.3 {
        let f = frames(), now = CACurrentMediaTime(); samples += 1
        for (id, r) in f {
            if let l = last[id], l != r.minX {
                if let w = when[id] { intervals[id]!.append((now - w) * 1000) }
                when[id] = now
            }
            last[id] = r.minX
        }
        if let x = f[a.id], let y = f[b.id], when.count > 0, let newest = when.values.max(), now - newest < 0.03 {
            let (l, r) = x.minX < y.minX ? (x, y) : (y, x)
            seams.append(r.minX - l.maxX)
        }
        usleep(800)
        RunLoop.main.run(until: Date())
    }
    print("to \(app.localizedName ?? "?") (\(samples) samples)")
    for (n, id) in [(names[0], a.id), (names[1], b.id)] {
        let i = intervals[id]!
        print(String(format: "   %@: %d moves, interval ms median %.1f  p95 %.1f  worst %.1f",
                     n as NSString, i.count + (when[id] == nil ? 0 : 1), pct(i, 0.5), pct(i, 0.95), i.max() ?? 0))
    }
    print(String(format: "   worst visible gap %.0f px, worst hidden overlap %.0f px", max(0, seams.max() ?? 0), max(0, -(seams.min() ?? 0))))
}
