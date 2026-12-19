import AppKit
import StashCore
import SwiftUI

final class AppDelegate: NSObject, NSApplicationDelegate, NSPopoverDelegate {
    private var store: HistoryStore!
    private var model: AppModel!
    private var monitor: ClipboardMonitor!
    private var statusItem: NSStatusItem!
    private let popover = NSPopover()
    private var hotKey: HotKey!
    private var keyMonitor: Any?
    private var flagsMonitor: Any?
    private var clickMonitors: [Any] = []
    private var secretTimer: Timer?
    private var previousApp: NSRunningApplication?
    private var settingsWindow: NSWindow?
    private var expiryTimer: Timer?
    private let explainedKey = "ExplainedPasteboardAccess"

    func applicationDidFinishLaunching(_ notification: Notification) {
        let probe = ProcessInfo.processInfo.environment["STASH_PROBE"]
        store = probe == nil
            ? HistoryStore(directory: AppInfo.dataDirectory, key: DataKey(service: AppInfo.keychainService))
            : HistoryStore(directory: FileManager.default.temporaryDirectory.appendingPathComponent("stash-probe"),
                           key: DataKey(service: AppInfo.keychainService + ".test"))
        store.load()
        model = AppModel(store: store)
        store.onChange = { [weak self] in self?.model.refresh() }
        store.expire(model.prefs.limits)
        model.refresh()

        monitor = ClipboardMonitor(pasteboard: .general, store: store, excluded: { [weak self] in Set(self?.model.prefs.excludedApps ?? []) })
        monitor.mayRead = { NSPasteboard.general.accessBehavior != .alwaysDeny }
        monitor.afterCapture = { [weak self] in guard let self else { return }; self.store.expire(self.model.prefs.limits) }
        monitor.keepSecrets = { [weak self] in self?.model.prefs.rememberSecrets ?? false }
        monitor.autoShelf = { [weak self] in self?.model.prefs.autoShelf ?? false }
        store.pruneShelf()

        model.onPaste = { [weak self] item in self?.paste(item) }
        model.onCopy = { [weak self] item in self?.copyOnly(item) }
        model.onShelfCopy = { [weak self] in self?.monitor.copyShelf(); self?.popover.performClose(nil) }
        model.onShelfCopyPaths = { [weak self] in self?.monitor.copyShelfPaths(); self?.popover.performClose(nil) }
        model.onOpenSettings = { [weak self] in self?.showSettings() }
        model.onExplained = { [weak self] in self?.finishExplainer() }
        model.onPrefs = { [weak self] old in self?.prefsChanged(from: old) }

        setUpStatusItem()
        // Closed by our own outside-click monitors (as in Disk Atlas): a transient
        // popover closes as soon as activation is refused or focus moves.
        popover.behavior = .applicationDefined
        popover.animates = false
        popover.appearance = model.theme.appearance
        popover.contentSize = NSSize(width: 360, height: 480)
        popover.contentViewController = NSHostingController(rootView: PopoverView(model: model))
        popover.delegate = self

        hotKey = HotKey { [weak self] in self?.togglePopover() }
        model.hotKeyProblem = hotKey.register(model.prefs.hotKey)
        NSLog("Stash: hotkey %@: %@", model.prefs.hotKey.label, model.hotKeyProblem ?? "registered")

        expiryTimer = Timer.scheduledTimer(withTimeInterval: 600, repeats: true) { [weak self] _ in
            guard let self else { return }
            self.store.expire(self.model.prefs.limits)
        }
        secretTimer = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] _ in
            guard let self, !self.store.secrets.isEmpty else { return }
            if self.store.expireSecrets(maxAge: TimeInterval(self.model.prefs.secretSeconds)) == 0, self.popover.isShown {
                self.model.objectWillChange.send() // the "40s left" countdown
            }
        }
        // Passwords never outlive a locked or sleeping Mac.
        let ws = NSWorkspace.shared.notificationCenter
        for name in [NSWorkspace.screensDidSleepNotification, NSWorkspace.willSleepNotification, NSWorkspace.sessionDidResignActiveNotification] {
            ws.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in self?.store.clearSecrets() }
        }
        DistributedNotificationCenter.default().addObserver(forName: Notification.Name("com.apple.screenIsLocked"), object: nil, queue: .main) { [weak self] _ in
            self?.store.clearSecrets()
        }

        if let probe {
            runProbe(to: probe)
            return
        }
        model.access = NSPasteboard.general.accessBehavior
        NSLog("Stash: pasteboard accessBehavior %ld, accessibility %d, store %@", model.access.rawValue, AXIsProcessTrusted() ? 1 : 0, "\(store.status)")
        if model.access == .default && !UserDefaults.standard.bool(forKey: explainedKey) {
            model.needsExplainer = true
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { [weak self] in self?.showPopover() }
        } else {
            monitor.start()
        }
    }

    /// STASH_PROBE=<png>: opens the real popover from the status item over a
    /// throwaway store (test keychain service, no clipboard monitor), renders
    /// it to <png>, then quits. For checking the live popover without Screen Recording.
    private func runProbe(to path: String) {
        store.add(Captured(kind: .text, text: "Probe item: the live popover renders", digest: Capture.digest("text", "probe")),
                  source: SourceApp(bundleID: "com.apple.TextEdit", name: "TextEdit"))
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { [self] in
            showPopover()
            DispatchQueue.main.asyncAfter(deadline: .now() + 1) { [self] in
                let button = statusItem.button
                NSLog("Stash probe: status button window %@, popover shown %d, popover frame %@",
                      NSStringFromRect(button?.window?.frame ?? .zero), popover.isShown ? 1 : 0,
                      NSStringFromRect(popover.contentViewController?.view.window?.frame ?? .zero))
                if let view = popover.contentViewController?.view, let rep = view.bitmapImageRepForCachingDisplay(in: view.bounds) {
                    view.cacheDisplay(in: view.bounds, to: rep)
                    try? rep.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: path))
                }
                store.forgetEverything()
                NSApp.terminate(nil)
            }
        }
    }

    func applicationWillTerminate(_ notification: Notification) {
        if ProcessInfo.processInfo.environment["STASH_PROBE"] == nil { store.saveNow() }
    }

    // MARK: Status item and popover

    private func setUpStatusItem() {
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        guard let button = statusItem.button else { return }
        let image = NSImage(systemSymbolName: "clipboard", accessibilityDescription: AppInfo.name)
        image?.isTemplate = true
        button.image = image
        button.toolTip = AppInfo.name
        button.target = self
        button.action = #selector(statusClicked(_:))
        button.sendAction(on: [.leftMouseUp, .rightMouseUp])
    }

    @objc private func statusClicked(_ sender: NSStatusBarButton) {
        if NSApp.currentEvent?.type == .rightMouseUp {
            let menu = NSMenu()
            menu.addItem(withTitle: "Settings…", action: #selector(openSettingsMenu), keyEquivalent: ",").target = self
            menu.addItem(.separator())
            menu.addItem(withTitle: "Quit \(AppInfo.name)", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
            statusItem.menu = menu
            statusItem.button?.performClick(nil)
            statusItem.menu = nil
        } else {
            togglePopover()
        }
    }

    @objc private func openSettingsMenu() { showSettings() }

    private func togglePopover() { popover.isShown ? popover.performClose(nil) : showPopover() }

    private func showPopover() {
        guard let button = statusItem.button else { return }
        if let front = NSWorkspace.shared.frontmostApplication, front.processIdentifier != ProcessInfo.processInfo.processIdentifier {
            previousApp = front
        }
        store.pruneShelf()
        model.willShow()
        popover.show(relativeTo: button.bounds, of: button, preferredEdge: .minY)
        NSApp.activate(ignoringOtherApps: true)
        popover.contentViewController?.view.window?.makeKey()
        installKeys()
        watchOutsideClicks()
    }

    private func watchOutsideClicks() {
        guard clickMonitors.isEmpty else { return }
        let mask: NSEvent.EventTypeMask = [.leftMouseDown, .rightMouseDown, .otherMouseDown]
        if let global = NSEvent.addGlobalMonitorForEvents(matching: mask, handler: { [weak self] _ in self?.popover.performClose(nil) }) {
            clickMonitors.append(global)
        }
        if let local = NSEvent.addLocalMonitorForEvents(matching: mask, handler: { [weak self] event in
            guard let self else { return event }
            // The status button toggles the popover itself.
            if event.window !== self.popover.contentViewController?.view.window && event.window !== self.statusItem.button?.window {
                self.popover.performClose(nil)
            }
            return event
        }) {
            clickMonitors.append(local)
        }
    }

    func popoverDidClose(_ notification: Notification) {
        if let keyMonitor { NSEvent.removeMonitor(keyMonitor) }
        keyMonitor = nil
        if let flagsMonitor { NSEvent.removeMonitor(flagsMonitor) }
        flagsMonitor = nil
        model.revealing = false
        clickMonitors.forEach(NSEvent.removeMonitor)
        clickMonitors = []
    }

    private func installKeys() {
        if flagsMonitor == nil {
            flagsMonitor = NSEvent.addLocalMonitorForEvents(matching: .flagsChanged) { [weak self] event in
                self?.model.revealing = event.modifierFlags.contains(.option)
                return event
            }
        }
        guard keyMonitor == nil else { return }
        keyMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            guard let self, self.popover.isShown, event.window === self.popover.contentViewController?.view.window else { return event }
            let cmd = event.modifierFlags.contains(.command)
            switch event.keyCode {
            case 125: model.move(1); return nil
            case 126: model.move(-1); return nil
            case 36, 76: if !model.needsExplainer { model.pasteSelected() }; return nil
            case 53:
                if model.query.isEmpty { popover.performClose(nil) } else { model.query = "" }
                return nil
            case 51 where cmd: model.deleteSelected(); return nil
            default: break
            }
            guard cmd, let c = event.charactersIgnoringModifiers?.lowercased() else { return event }
            if let n = Int(c), (1...9).contains(n) { model.pick(n - 1); return nil }
            switch c {
            case "p": model.togglePinSelected(); return nil
            case "b": model.addSelectedToShelf(); return nil
            case ",": showSettings(); return nil
            default: return event
            }
        }
    }

    // MARK: Paste

    private func paste(_ item: ClipItem) {
        monitor.copyBack(item)
        popover.performClose(nil)
        let target = previousApp
        target?.activate()
        guard AXIsProcessTrusted() else { return }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) {
            if NSWorkspace.shared.frontmostApplication?.processIdentifier == target?.processIdentifier { Permissions.sendPaste() }
        }
    }

    /// A click: copy, flash "Copied" on the row, close. No paste.
    private func copyOnly(_ item: ClipItem) {
        monitor.copyBack(item)
        model.copiedID = item.id
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) { [weak self] in
            guard let self else { return }
            self.popover.performClose(nil)
            self.model.copiedID = nil
        }
    }

    private func finishExplainer() {
        UserDefaults.standard.set(true, forKey: explainedKey)
        model.needsExplainer = false
        monitor.start()
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) { [weak self] in self?.model.access = NSPasteboard.general.accessBehavior }
    }

    private func prefsChanged(from old: Preferences) {
        if old.hotKey != model.prefs.hotKey { model.hotKeyProblem = hotKey.register(model.prefs.hotKey) }
        if old.limits != model.prefs.limits { store.expire(model.prefs.limits) }
        if !model.prefs.rememberSecrets { store.clearSecrets() }
        if old.theme != model.prefs.theme {
            popover.appearance = model.theme.appearance
            settingsWindow?.appearance = model.theme.appearance
        }
    }

    // MARK: Settings

    private func showSettings() {
        popover.performClose(nil)
        model.axTrusted = AXIsProcessTrusted()
        model.access = NSPasteboard.general.accessBehavior
        model.loginItem = LoginItem.state
        if settingsWindow == nil {
            let view = SettingsView(model: model, onClear: { [weak self] in self?.confirmClear() }, onForget: { [weak self] in self?.confirmForget() })
            let window = NSWindow(contentViewController: NSHostingController(rootView: view))
            window.title = "\(AppInfo.name) Settings"
            window.styleMask = [.titled, .closable]
            window.appearance = model.theme.appearance
            window.isReleasedWhenClosed = false
            window.center()
            settingsWindow = window
        }
        NSApp.activate(ignoringOtherApps: true)
        settingsWindow?.makeKeyAndOrderFront(nil)
    }

    private func confirmClear() {
        let alert = NSAlert()
        alert.messageText = "Clear history?"
        alert.informativeText = "Removes every item that isn't pinned. Pinned items stay."
        alert.addButton(withTitle: "Clear History")
        alert.addButton(withTitle: "Cancel")
        guard runSheet(alert) == .alertFirstButtonReturn else { return }
        store.clearUnpinned()
        store.saveNow()
    }

    private func confirmForget() {
        let alert = NSAlert()
        alert.alertStyle = .critical
        alert.messageText = "Forget everything?"
        alert.informativeText = "Deletes all history, including pinned items, and the encryption key in your keychain. This can't be undone."
        alert.addButton(withTitle: "Forget Everything").hasDestructiveAction = true
        alert.addButton(withTitle: "Cancel")
        guard runSheet(alert) == .alertFirstButtonReturn else { return }
        store.forgetEverything()
        monitor.skipCurrent()
        model.refresh()
    }

    private func runSheet(_ alert: NSAlert) -> NSApplication.ModalResponse { alert.runModal() }
}
