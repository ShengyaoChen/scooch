import AppKit

/// What macOS's own window tiling is set to do, so Scooch can stay out of its way.
/// macOS owns the screen edges; Scooch's corner zones start just inside them.
struct MacTiling {
    var sideEdges = true
    var topEdge = true
    var optionKey = true

    /// How close to the left or right edge counts as macOS's territory.
    static let edgeMargin: CGFloat = 16

    /// System Settings > Desktop & Dock > Windows. All three are on unless turned off.
    static func current() -> MacTiling {
        let domain = "com.apple.WindowManager" as CFString
        CFPreferencesAppSynchronize(domain)
        func isOn(_ key: String) -> Bool { CFPreferencesCopyAppValue(key as CFString, domain) as? Bool ?? true }
        return MacTiling(sideEdges: isOn("EnableTilingByEdgeDrag"), topEdge: isOn("EnableTopTilingByEdgeDrag"),
                         optionKey: isOn("EnableTilingOptionAccelerator"))
    }

    /// Whether macOS would tile a window dropped here. `screen` is the whole display and
    /// `area` the part below the menu bar.
    func claims(_ p: CGPoint, screen: CGRect, area: CGRect, optionDown: Bool) -> Bool {
        if optionKey && optionDown { return true }
        if topEdge && p.y <= max(area.minY, screen.minY + 2) { return true }
        return sideEdges && (p.x <= screen.minX + Self.edgeMargin || p.x >= screen.maxX - Self.edgeMargin)
    }

    /// Whether a frame looks like a macOS tile: every edge on a half, third or quarter line
    /// of the screen, give or take the optional margin around tiled windows.
    static func isTile(_ f: CGRect, in area: CGRect) -> Bool {
        func onLine(_ v: CGFloat, _ start: CGFloat, _ length: CGFloat, _ lines: [CGFloat]) -> Bool {
            lines.contains { abs(start + length * $0 - v) <= 12 }
        }
        let columns: [CGFloat] = [0, 1/4, 1/3, 1/2, 2/3, 3/4, 1], rows: [CGFloat] = [0, 1/2, 1]
        return onLine(f.minX, area.minX, area.width, columns) && onLine(f.maxX, area.minX, area.width, columns)
            && onLine(f.minY, area.minY, area.height, rows) && onLine(f.maxY, area.minY, area.height, rows)
    }
}
