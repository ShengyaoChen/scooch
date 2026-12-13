import AppKit

/// One connected monitor. Frames use the Accessibility coordinate space (see `Screen`).
struct Display: Equatable {
    let id: CGDirectDisplayID
    /// Identifies the physical monitor, even after it has been unplugged and reconnected.
    let uuid: String
    /// The whole monitor.
    let full: CGRect
    /// The part not taken by the menu bar or Dock.
    let area: CGRect

    init?(_ screen: NSScreen) {
        guard let number = screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber
        else { return nil }
        id = number.uint32Value
        uuid = CGDisplayCreateUUIDFromDisplayID(id).flatMap { CFUUIDCreateString(nil, $0.takeRetainedValue()) as String? }
            ?? "\(id)"
        full = Screen.flip(screen.frame)
        area = Screen.flip(screen.visibleFrame)
    }

    /// All monitors, the one with the menu bar first.
    static var all: [Display] { NSScreen.screens.compactMap(Display.init) }

    static func at(_ point: CGPoint) -> Display? {
        all.first { $0.full.contains(point) } ?? all.first { $0.full.insetBy(dx: -1, dy: -1).contains(point) }
    }

    var screen: NSScreen? { NSScreen.screens.first { Display($0)?.id == id } }

    /// Whether another monitor sits where a window pushed off this side would end up.
    func hasNeighbour(on side: Side) -> Bool {
        let outside = CGRect(x: side == .left ? full.minX - full.width : full.maxX, y: area.minY,
                             width: full.width, height: area.height)
        return Display.all.contains { $0.id != id && $0.full.intersects(outside) }
    }
}
