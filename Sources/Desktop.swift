import CoreGraphics
import Foundation

// Private calls: macOS has no public way to ask which Desktop a window is on.
@_silgen_name("CGSMainConnectionID") private func CGSMainConnectionID() -> Int32
@_silgen_name("CGSCopyManagedDisplaySpaces") private func CGSCopyManagedDisplaySpaces(_ c: Int32) -> CFArray?
@_silgen_name("CGSCopySpacesForWindows")
private func CGSCopySpacesForWindows(_ c: Int32, _ mask: Int32, _ windows: CFArray) -> CFArray?

enum Desktop {
    /// "Desktop 2", numbered as in Mission Control. Nil if macOS won't say.
    static func name(forWindow id: CGWindowID) -> String? {
        let connection = CGSMainConnectionID()
        let everySpace: Int32 = 7
        let spaces = CGSCopySpacesForWindows(connection, everySpace, [NSNumber(value: id)] as CFArray) as? [NSNumber] ?? []
        guard let space = spaces.first else { return nil }
        if spaces.count > 1 { return "All Desktops" }
        let displays = CGSCopyManagedDisplaySpaces(connection) as? [[String: Any]] ?? []
        let desktops = displays.flatMap { $0["Spaces"] as? [[String: Any]] ?? [] }
            .filter { ($0["type"] as? Int) == 0 } // leaves out full-screen apps
            .compactMap { $0["ManagedSpaceID"] as? NSNumber }
        return desktops.firstIndex(of: space).map { "Desktop \($0 + 1)" }
    }
}
