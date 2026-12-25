import AppKit
import ServiceManagement
import os

let log = Logger(subsystem: "local.menuhover", category: "app")

/// Texts are English; sl.lproj holds the Slovenian ones.
func tr(_ text: String) -> String { NSLocalizedString(text, comment: "") }

/// The macOS 27 setting that hides File/Edit/View… until the pointer reaches the menu bar.
enum HoverSetting {
    static let domain = "com.apple.MenuBar"
    static let key = "MenuBarShowMenuItemsOnHover"

    /// macOS protects this folder and never asks: only Full Disk Access opens it.
    static func hasAccess() -> Bool {
        guard let dir = opendir(NSHomeDirectory() + "/Library/Group Containers/" + domain) else {
            return errno == ENOENT
        }
        closedir(dir)
        return true
    }

    static func read() -> Bool {
        run(["read", domain, key]).output == "1"
    }

    /// Returns true only if the setting really has the requested value afterwards.
    static func write(_ on: Bool) -> Bool {
        if on {
            guard run(["write", domain, key, "-bool", "true"]).ok else { return false }
        } else if read() {
            guard run(["delete", domain, key]).ok else { return false }
        }
        return read() == on
    }

    private static func run(_ args: [String]) -> (ok: Bool, output: String) {
        let process = Process(), outPipe = Pipe(), errPipe = Pipe()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/defaults")
        process.arguments = ["-container", domain] + args
        process.standardOutput = outPipe
        process.standardError = errPipe
        do { try process.run() } catch {
            log.error("defaults launch failed: \(error.localizedDescription, privacy: .public)")
            return (false, "")
        }
        let data = outPipe.fileHandleForReading.readDataToEndOfFile()
        let errData = errPipe.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        let output = String(decoding: data, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)
        if process.terminationStatus != 0, args.first != "read" {
            let err = String(decoding: errData, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)
            log.error("defaults \(args.joined(separator: " "), privacy: .public) failed (\(process.terminationStatus)): \(err, privacy: .public)")
        }
        return (process.terminationStatus == 0, output)
    }
}

final class AppDelegate: NSObject, NSApplicationDelegate {
    private let item = NSStatusBar.system.statusItem(withLength: BarController.iconLength)
    private let queue = DispatchQueue(label: "local.menuhover.setting")
    private let prefs = UserDefaults.standard
    private var hasAccess = true
    private var checkedAccess = false
    private var showingAccessAlert = false
    private var launchWork: DispatchWorkItem?
    private lazy var bar = BarController(item: item)

    private var wantsHidden: Bool {
        get { prefs.object(forKey: "hidden") as? Bool ?? true }
        set { prefs.set(newValue, forKey: "hidden") }
    }

    private var config: BarConfig {
        get {
            func visibility(_ key: String) -> Visibility { prefs.string(forKey: key).flatMap(Visibility.init) ?? .hover }
            return BarConfig(menus: visibility("menus"), icons: visibility("icons"),
                             linked: prefs.object(forKey: "linked") as? Bool ?? true)
        }
        set {
            prefs.set(newValue.menus.rawValue, forKey: "menus")
            prefs.set(newValue.icons.rawValue, forKey: "icons")
            prefs.set(newValue.linked, forKey: "linked")
        }
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        if Bundle.main.bundlePath.contains("/AppTranslocation/") {
            explainTranslocation()
            return
        }

        bar.onChange = { [weak self] in self?.updateIcon() }

        // Start just left of the battery; after that macOS remembers where the user drags it (⌘-drag).
        let positionKey = "NSStatusItem Preferred Position MenuHover"
        if prefs.object(forKey: positionKey) == nil { prefs.set(180, forKey: positionKey) }
        item.autosaveName = "MenuHover"
        item.button?.target = self
        item.button?.action = #selector(clicked)
        item.button?.sendAction(on: [.leftMouseUp, .rightMouseUp])
        updateIcon()

        // The icon needs a moment to get its place before its position can be measured.
        let work = DispatchWorkItem { [weak self] in
            guard let self else { return }
            self.launchWork = nil
            self.apply(self.wantsHidden)
        }
        launchWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 1, execute: work)
    }

    /// Opening the app again reaches the menu even when the icons are always hidden.
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows: Bool) -> Bool {
        showMenuAtPointer()
        return false
    }

    @objc private func clicked() {
        let event = NSApp.currentEvent
        if event?.type == .rightMouseUp || event?.modifierFlags.contains(.control) == true {
            showMenu()
        } else {
            toggle()
        }
    }

    @objc private func toggle() {
        apply(checkedAccess && hasAccess ? !wantsHidden : wantsHidden)
    }

    private func apply(_ hidden: Bool) {
        launchWork?.cancel()
        launchWork = nil
        updateIcon()
        let config = self.config
        queue.async {
            let ok = HoverSetting.hasAccess() && HoverSetting.write(hidden && config.menus != .shown)
            log.notice("apply hidden=\(hidden) ok=\(ok)")
            DispatchQueue.main.async {
                self.checkedAccess = true
                self.hasAccess = ok
                if ok {
                    self.wantsHidden = hidden
                    // Only on first working launch, so that turning it off later sticks.
                    if !self.prefs.bool(forKey: "didSetUpLogin") {
                        self.setLogin(true)
                        self.prefs.set(true, forKey: "didSetUpLogin")
                    }
                }
                self.updateIcon()
                self.bar.config = ok && hidden ? config : nil
                if !ok { self.explainAccess() }
            }
        }
    }

    private func updateIcon() {
        let symbol = !hasAccess ? "exclamationmark.triangle"
            : wantsHidden ? "menubar.arrow.up.rectangle" : "menubar.rectangle"
        let text = !hasAccess ? tr("MenuHover needs permission")
            : wantsHidden ? tr("Hiding is on (click: turn off, right-click: settings)") : tr("Hiding is off (click: turn on, right-click: settings)")
        let image = NSImage(systemSymbolName: symbol, accessibilityDescription: text)
        item.button?.image = bar.isCollapsed ? image.map { leading($0, in: item.length) } : image
        item.button?.toolTip = text
    }

    /// Keeps the symbol at the left end of the widened item, so it fades in place instead of sliding to the middle.
    private func leading(_ symbol: NSImage, in width: CGFloat) -> NSImage {
        let size = symbol.size
        let image = NSImage(size: NSSize(width: width, height: size.height), flipped: false) { _ in
            symbol.draw(in: NSRect(x: (BarController.iconLength - size.width) / 2, y: 0, width: size.width, height: size.height))
            return true
        }
        image.isTemplate = true
        return image
    }

    private func showMenu() {
        item.menu = makeMenu()
        item.button?.performClick(nil)
        item.menu = nil
    }

    private func showMenuAtPointer() {
        // Not from inside the click or reopen event itself, which would swallow the menu.
        DispatchQueue.main.async { self.makeMenu().popUp(positioning: nil, at: NSEvent.mouseLocation, in: nil) }
    }

    private func makeMenu() -> NSMenu {
        let menu = NSMenu(), config = self.config
        if hasAccess {
            add(to: menu, tr("Hide Menu Bar Items"), #selector(toggle), on: wantsHidden)
        } else {
            add(to: menu, tr("Allow Access…"), #selector(toggle))
        }
        let titles: [Visibility: String] = [.hover: tr("Show on Hover"), .shown: tr("Always Show"), .hidden: tr("Always Hide")]
        for (header, current, action) in [(tr("Menus (Left)"), config.menus, #selector(chooseMenus)),
                                          (tr("Icons (Right)"), config.icons, #selector(chooseIcons))] {
            menu.addItem(.separator())
            menu.addItem(.sectionHeader(title: header))
            for option in Visibility.allCases {
                add(to: menu, titles[option]!, action, on: option == current).representedObject = option.rawValue
            }
        }
        menu.addItem(.separator())
        // Only matters when at least one side reacts to hovering.
        let linked = add(to: menu, tr("Hover Shows Both Sides"), #selector(toggleLinked), on: config.linked)
        if config.menus != .hover && config.icons != .hover { linked.action = nil }
        if config.needsAccessibility && !AXIsProcessTrusted() {
            add(to: menu, tr("⚠️ Allow Accessibility for This Mode…"), #selector(askForAccessibility))
        }
        menu.addItem(.separator())
        add(to: menu, tr("Open at Login"), #selector(toggleLogin), on: SMAppService.mainApp.status == .enabled)
        add(to: menu, tr("Restore Menu Bar and Quit"), #selector(quit))
        return menu
    }

    @discardableResult
    private func add(to menu: NSMenu, _ title: String, _ action: Selector, on: Bool = false) -> NSMenuItem {
        let entry = NSMenuItem(title: title, action: action, keyEquivalent: "")
        entry.target = self
        entry.state = on ? .on : .off
        menu.addItem(entry)
        return entry
    }

    @objc private func chooseMenus(_ sender: NSMenuItem) {
        change { $0.menus = (sender.representedObject as? String).flatMap(Visibility.init) ?? .hover }
    }

    @objc private func chooseIcons(_ sender: NSMenuItem) {
        change { $0.icons = (sender.representedObject as? String).flatMap(Visibility.init) ?? .hover }
        if config.icons == .hidden { explainHiddenIcons() }
    }

    @objc private func toggleLinked() {
        change { $0.linked.toggle() }
    }

    /// Choosing a mode also turns hiding on, since that is what the user is asking for.
    private func change(_ edit: (inout BarConfig) -> Void) {
        var new = config
        edit(&new)
        config = new
        log.notice("menus=\(new.menus.rawValue, privacy: .public) icons=\(new.icons.rawValue, privacy: .public) linked=\(new.linked)")
        apply(true)
        if new.needsAccessibility && !AXIsProcessTrusted() { askForAccessibility() }
    }

    /// Needed only to keep menus hidden while the pointer is over the icons, until one is clicked.
    @objc private func askForAccessibility() {
        AXIsProcessTrustedWithOptions(["AXTrustedCheckOptionPrompt": true] as CFDictionary)
    }

    @objc private func toggleLogin() {
        setLogin(SMAppService.mainApp.status != .enabled)
    }

    private func setLogin(_ on: Bool) {
        do {
            if on { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }
        } catch {
            log.error("login item: \(error.localizedDescription, privacy: .public)")
        }
        log.notice("login item status=\(SMAppService.mainApp.status.rawValue)")
        if on && SMAppService.mainApp.status == .requiresApproval {
            SMAppService.openSystemSettingsLoginItems()
        }
    }

    /// Quitting puts the normal menu bar back; the next launch hides it again if it was hidden.
    @objc private func quit() {
        queue.async {
            let ok = HoverSetting.write(false)
            log.notice("quit restored=\(ok)")
            DispatchQueue.main.async { NSApp.terminate(nil) }
        }
    }

    private func present(_ alert: NSAlert) -> NSApplication.ModalResponse {
        alert.window.level = .floating
        NSApp.activate()
        return alert.runModal()
    }

    private func explainTranslocation() {
        let alert = NSAlert()
        alert.messageText = tr("Move MenuHover to Applications")
        alert.informativeText = tr("MenuHover was opened from Downloads or a temporary folder. Move it to the Applications folder and open it from there so macOS permissions and Open at Login work properly.")
        alert.addButton(withTitle: tr("Open Applications Folder"))
        alert.addButton(withTitle: tr("Quit"))
        if present(alert) == .alertFirstButtonReturn {
            NSWorkspace.shared.open(URL(fileURLWithPath: "/Applications"))
        }
        NSApp.terminate(nil)
    }

    private func explainHiddenIcons() {
        let alert = NSAlert()
        alert.messageText = tr("The MenuHover icon will be hidden too")
        alert.informativeText = tr("To reach the settings, open MenuHover again (⌘ Space, type MenuHover, Return).")
        alert.addButton(withTitle: tr("OK"))
        alert.addButton(withTitle: tr("Show on Hover Instead"))
        if present(alert) == .alertSecondButtonReturn { change { $0.icons = .hover } }
    }

    private func explainAccess() {
        guard !showingAccessAlert else { return }
        showingAccessAlert = true
        defer { showingAccessAlert = false }
        let alert = NSAlert()
        alert.messageText = tr("MenuHover needs permission")
        alert.informativeText = tr("macOS protects the menu bar settings. In System Settings, under Full Disk Access, turn on MenuHover (if it isn't listed, add it with +) and choose Quit & Reopen.")
        alert.addButton(withTitle: tr("Open Settings"))
        alert.addButton(withTitle: tr("Cancel"))
        if present(alert) == .alertFirstButtonReturn {
            NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_AllFiles")!)
        }
    }
}

let app = NSApplication.shared
let delegate = AppDelegate()
app.delegate = delegate
app.setActivationPolicy(.accessory)
app.run()
