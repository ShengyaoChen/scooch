import Foundation

/// How much of the screen the front window takes, in percent, remembered for each monitor.
enum WidthSettings {
    static let range = 60...95
    private static let key = "widthByMonitor"
    private static var defaults: UserDefaults { .standard }

    static func percent(for display: Display) -> Int {
        let own = (defaults.dictionary(forKey: key) as? [String: Int])?[display.uuid]
        return min(max(own ?? initial, range.lowerBound), range.upperBound)
    }

    static func setPercent(_ percent: Int, for display: Display) {
        var all = defaults.dictionary(forKey: key) as? [String: Int] ?? [:]
        all[display.uuid] = percent
        defaults.set(all, forKey: key)
    }

    /// The fraction the background window keeps visible.
    static func strip(for display: Display) -> CGFloat { CGFloat(100 - percent(for: display)) / 100 }

    /// For monitors without their own width yet: the single width, or strip width, earlier versions saved.
    private static var initial: Int {
        defaults.object(forKey: "widthPercent") as? Int
            ?? (defaults.object(forKey: "stripPercent") as? Int).map { 100 - $0 } ?? 90
    }
}
