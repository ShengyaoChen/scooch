import AppKit
import ApplicationServices
import ServiceManagement

final class AppDelegate: NSObject, NSApplicationDelegate, NSMenuDelegate {
    private let statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
    private lazy var pairing = DragPairing(strip: WidthSettings.strip(for:))

    func applicationDidFinishLaunching(_ notification: Notification) {
        // Don't let one unresponsive app freeze us.
        AXUIElementSetMessagingTimeout(AXUIElementCreateSystemWide(), 1)

        if let saved = UserDefaults.standard.string(forKey: "animationSpeed") {
            Slide.speed = Slide.Speed(rawValue: saved) ?? .normal
        }

        let menu = NSMenu()
        menu.delegate = self
        statusItem.menu = menu
        // A hidden icon stays hidden when macOS starts us at login. Opening the app by hand shows it.
        setIconHidden(iconHidden && launchedAtLogin || CommandLine.arguments.contains("--hide-icon"))
        updateIcon()

        pairing.onChange = { [weak self] in self?.updateIcon() }
        // Each Desktop has its own pair, or none.
        NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.activeSpaceDidChangeNotification, object: nil, queue: .main
        ) { [weak self] _ in self?.updateIcon() }
        pairing.start()
        NSLog("Scooch: started, accessibility access: %@", hasPermission(prompt: true) ? "yes" : "no")
        NSLog("Scooch: open at login status %d", SMAppService.mainApp.status.rawValue) // 1 is on

        // For development: Scooch --pair "Left App" ["Middle App"] "Right App"
        let args = CommandLine.arguments
        if let i = args.firstIndex(of: "--pair") {
            let names = args[(i + 1)...].prefix { !$0.hasPrefix("-") }
            if names.count == 2 { pairing.pair(Array(zip(names, [.left, .right]))) }
            // The middle one last, so it ends up in front.
            if names.count == 3 { pairing.pair([(names[i + 1], .left), (names[i + 3], .right), (names[i + 2], .middle)]) }
        }
    }

    /// Called when the app is opened while it is already running.
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows: Bool) -> Bool {
        setIconHidden(false)
        return false
    }

    func applicationWillTerminate(_ notification: Notification) { pairing.restoreAll() }

    private func hasPermission(prompt: Bool) -> Bool {
        let key = kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String
        return AXIsProcessTrustedWithOptions([key: prompt] as CFDictionary)
    }

    private func updateIcon() {
        statusItem.button?.image = MenuBarIcon.image(front: pairing.visiblePair?.front)
    }

    // MARK: Hiding the icon

    private var iconHidden: Bool { UserDefaults.standard.bool(forKey: "iconHidden") }

    private func setIconHidden(_ hidden: Bool) {
        UserDefaults.standard.set(hidden, forKey: "iconHidden")
        statusItem.isVisible = !hidden
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { [weak self] in
            // A hidden icon has no height.
            NSLog("Scooch: menu bar icon %@, frame %@", hidden ? "hidden" : "shown",
                  NSStringFromRect(self?.statusItem.button?.window?.frame ?? .zero))
        }
    }

    /// Only meaningful while the app is launching.
    private var launchedAtLogin: Bool {
        let event = NSAppleEventManager.shared().currentAppleEvent
        return event?.eventID == AEEventID(kAEOpenApplication)
            && event?.paramDescriptor(forKeyword: AEKeyword(keyAEPropData))?.enumCodeValue == OSType(keyAELaunchedAsLogInItem)
    }

    @objc private func hideIcon() {
        let alert = NSAlert()
        alert.messageText = "Hide the menu bar icon?"
        alert.informativeText = "Scooch will keep running, and your windows stay paired. To show the icon again, just open Scooch again."
        alert.addButton(withTitle: "Hide Icon")
        alert.addButton(withTitle: "Cancel")
        NSApp.activate()
        let hide = alert.runModal() == .alertFirstButtonReturn
        NSApp.hide(nil) // gives focus back to the app you were in
        if hide { setIconHidden(true) }
    }

    // MARK: Actions

    @objc private func restoreAll() { pairing.restoreAll() }

    @objc private func chooseSpeed(_ item: NSMenuItem) {
        guard let raw = item.representedObject as? String, let speed = Slide.Speed(rawValue: raw) else { return }
        Slide.speed = speed
        UserDefaults.standard.set(raw, forKey: "animationSpeed")
    }

    @objc private func openPermissionSettings() {
        _ = hasPermission(prompt: true)
        NSWorkspace.shared.open(URL(string:
            "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility")!)
    }

    @objc private func toggleOpenAtLogin() {
        let service = SMAppService.mainApp
        do {
            switch service.status {
            case .enabled: try service.unregister()
            case .requiresApproval: SMAppService.openSystemSettingsLoginItems() // switched off there by the user
            default:
                try service.register()
                if service.status == .requiresApproval { SMAppService.openSystemSettingsLoginItems() }
            }
        } catch {
            NSLog("Scooch: could not change Open at Login: %@", error.localizedDescription)
            let alert = NSAlert()
            alert.messageText = "Couldn't change Open at Login"
            alert.informativeText = error.localizedDescription
            NSApp.activate()
            alert.runModal()
        }
        NSLog("Scooch: open at login status %d", service.status.rawValue)
    }

    // MARK: Menu

    func menuNeedsUpdate(_ menu: NSMenu) {
        menu.removeAllItems()
        if !hasPermission(prompt: false) {
            menu.addItem(withTitle: "Needs Accessibility access", action: nil, keyEquivalent: "")
            add(to: menu, "Open Settings…", #selector(openPermissionSettings))
        } else if pairing.stages.isEmpty {
            // Short lines: the longest one sets the width of the whole menu.
            menu.addItem(withTitle: "No paired windows", action: nil, keyEquivalent: "")
            menu.addItem(withTitle: "Drag two or three to the top", action: nil, keyEquivalent: "")
        } else {
            let labelled = pairing.stages.map { (label: self.label(for: $0), stage: $0) }
                .sorted { $0.label.localizedStandardCompare($1.label) == .orderedAscending }
            for (label, stage) in labelled {
                menu.addItem(.sectionHeader(title: label))
                // Until there are two windows, show which side is still free.
                let sides = stage.isPaired || stage.slots[.middle] != nil ? stage.sides : [.left, .right]
                let names = sides.map { stage.slots[$0]?.window.appName ?? "(empty)" }
                menu.addItem(withTitle: names.joined(separator: "  |  "), action: nil, keyEquivalent: "")
            }
            menu.addItem(.separator())
            add(to: menu, pairing.stages.count > 1 ? "Unpair All and Restore" : "Unpair and Restore", #selector(restoreAll))
        }
        menu.addItem(.separator())

        // One monitor: a plain "Width" slider. Several: one each, labelled with the monitor's name.
        let displays = Display.all
        if displays.count > 1 { menu.addItem(.sectionHeader(title: "Width")) }
        for display in displays {
            let title = displays.count > 1 ? display.screen?.localizedName ?? "Monitor" : "Width"
            let item = NSMenuItem(title: title, action: nil, keyEquivalent: "")
            item.view = WidthSlider(title: title, percent: WidthSettings.percent(for: display)) { [weak self] percent in
                WidthSettings.setPercent(percent, for: display)
                self?.pairing.widthChanged()
            }
            menu.addItem(item)
        }

        let speeds = NSMenu()
        for speed in Slide.Speed.allCases {
            let item = add(to: speeds, speed.title, #selector(chooseSpeed))
            item.representedObject = speed.rawValue
            item.state = speed == Slide.speed ? .on : .off
        }
        menu.addItem(withTitle: "Animation Speed", action: nil, keyEquivalent: "").submenu = speeds
        menu.addItem(.separator())
        let login = add(to: menu, "Open at Login", #selector(toggleOpenAtLogin))
        // Read each time, since it can also be changed in System Settings.
        switch SMAppService.mainApp.status {
        case .enabled: login.state = .on
        case .requiresApproval: login.state = .mixed
        default: login.state = .off
        }
        add(to: menu, "Hide Menu Bar Icon…", #selector(hideIcon))
        menu.addItem(.separator())
        menu.addItem(withTitle: "Quit Scooch", action: #selector(NSApplication.terminate), keyEquivalent: "q")
    }

    /// Where a pair is, such as "Desktop 1 – Built-in Retina Display".
    private func label(for stage: Stage) -> String {
        let desktop = stage.slots.values.lazy.compactMap { Desktop.name(forWindow: $0.window.id) }.first
        return [desktop, stage.display.screen?.localizedName].compactMap { $0 }.joined(separator: " – ")
    }

    @discardableResult
    private func add(to menu: NSMenu, _ title: String, _ action: Selector) -> NSMenuItem {
        let item = menu.addItem(withTitle: title, action: action, keyEquivalent: "")
        item.target = self
        return item
    }
}

let app = NSApplication.shared
let delegate = AppDelegate()
app.delegate = delegate
app.setActivationPolicy(.accessory)
app.run()
