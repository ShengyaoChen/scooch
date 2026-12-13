import AppKit
import ApplicationServices

// Private but long-stable call: the only reliable way to match an Accessibility
// window to its window-server ID. (Means the app can't ship on the Mac App Store.)
@_silgen_name("_AXUIElementGetWindow")
private func _AXUIElementGetWindow(_ element: AXUIElement, _ id: UnsafeMutablePointer<CGWindowID>) -> AXError

/// A window belonging to some other app, controlled through Accessibility.
/// All frames use the Accessibility coordinate space: origin top-left of the primary display.
struct Window: Equatable {
    let id: CGWindowID
    let pid: pid_t
    let element: AXUIElement

    init?(element: AXUIElement) {
        var id: CGWindowID = 0
        var pid: pid_t = 0
        guard _AXUIElementGetWindow(element, &id) == .success, id != 0,
              AXUIElementGetPid(element, &pid) == .success else { return nil }
        self.id = id
        self.pid = pid
        self.element = element
    }

    static func == (a: Window, b: Window) -> Bool { a.id == b.id }

    var appName: String { NSRunningApplication(processIdentifier: pid)?.localizedName ?? "App" }

    var isStandard: Bool {
        attribute(element, kAXSubroleAttribute) as? String == kAXStandardWindowSubrole
    }

    var isMinimized: Bool { attribute(element, kAXMinimizedAttribute) as? Bool ?? false }

    var frame: CGRect? {
        guard let p = attribute(element, kAXPositionAttribute),
              let s = attribute(element, kAXSizeAttribute) else { return nil }
        var origin = CGPoint.zero, size = CGSize.zero
        guard AXValueGetValue(p as! AXValue, .cgPoint, &origin),
              AXValueGetValue(s as! AXValue, .cgSize, &size) else { return nil }
        return CGRect(origin: origin, size: size)
    }

    func setFrame(_ rect: CGRect) {
        // Size is clamped by where the window currently is, so move, size, then move again.
        setPosition(rect.origin)
        setSize(rect.size)
        setPosition(rect.origin)
    }

    func setSize(_ size: CGSize) {
        var size = size
        if let v = AXValueCreate(.cgSize, &size) {
            AXUIElementSetAttributeValue(element, kAXSizeAttribute as CFString, v)
        }
    }

    func setPosition(_ point: CGPoint) {
        var point = point
        if let v = AXValueCreate(.cgPoint, &point) {
            AXUIElementSetAttributeValue(element, kAXPositionAttribute as CFString, v)
        }
    }

    /// Brings the window above others without giving its app keyboard focus.
    func raise() { AXUIElementPerformAction(element, kAXRaiseAction as CFString) }

    /// Brings the window to the front and gives it keyboard focus.
    func focus() {
        raise()
        AXUIElementSetAttributeValue(element, kAXMainAttribute as CFString, kCFBooleanTrue)
        AXUIElementSetAttributeValue(AXUIElementCreateApplication(pid),
                                     kAXFrontmostAttribute as CFString, kCFBooleanTrue)
    }

    /// Accessibility tools can switch this on in an app. While it is on, some apps (Chrome, for
    /// one) animate every move themselves, which fights any animation we do.
    static func enhancedUI(of pid: pid_t) -> Bool {
        attribute(AXUIElementCreateApplication(pid), "AXEnhancedUserInterface") as? Bool ?? false
    }

    static func setEnhancedUI(_ on: Bool, of pid: pid_t) {
        AXUIElementSetAttributeValue(AXUIElementCreateApplication(pid), "AXEnhancedUserInterface" as CFString,
                                     on ? kCFBooleanTrue : kCFBooleanFalse)
    }

    // MARK: Finding windows

    static func all(of pid: pid_t) -> [Window] {
        let app = AXUIElementCreateApplication(pid)
        return (attribute(app, kAXWindowsAttribute) as? [AXUIElement] ?? []).compactMap(Window.init)
    }

    /// The focused window of the frontmost app.
    static var focused: Window? {
        guard let pid = NSWorkspace.shared.frontmostApplication?.processIdentifier,
              let w = attribute(AXUIElementCreateApplication(pid), kAXFocusedWindowAttribute)
        else { return nil }
        return Window(element: w as! AXUIElement)
    }
}

private func attribute(_ element: AXUIElement, _ name: String) -> CFTypeRef? {
    var value: CFTypeRef?
    return AXUIElementCopyAttributeValue(element, name as CFString, &value) == .success ? value : nil
}

/// One entry of the window server's front-to-back list for the current Space.
struct StackEntry {
    let id: CGWindowID
    let pid: pid_t
    let frame: CGRect

    static func current() -> [StackEntry] {
        let options: CGWindowListOption = [.optionOnScreenOnly, .excludeDesktopElements]
        let list = CGWindowListCopyWindowInfo(options, kCGNullWindowID) as? [[String: Any]] ?? []
        return list.compactMap { info in
            guard info[kCGWindowLayer as String] as? Int == 0,
                  (info[kCGWindowAlpha as String] as? Double ?? 1) > 0,
                  let id = info[kCGWindowNumber as String] as? CGWindowID,
                  let pid = info[kCGWindowOwnerPID as String] as? pid_t,
                  let bounds = info[kCGWindowBounds as String] as? NSDictionary,
                  let frame = CGRect(dictionaryRepresentation: bounds) else { return nil }
            return StackEntry(id: id, pid: pid, frame: frame)
        }
    }
}

enum Screen {
    /// Converts between AppKit (bottom-left origin) and Accessibility (top-left origin) coordinates.
    static func flip(_ r: CGRect) -> CGRect {
        let primaryHeight = NSScreen.screens.first?.frame.height ?? 0
        return CGRect(x: r.minX, y: primaryHeight - r.maxY, width: r.width, height: r.height)
    }
}
