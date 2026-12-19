import AppKit
import ApplicationServices
import Carbon
import ServiceManagement
import StashCore

enum Permissions {
    static func requestAccessibility() {
        let options = [kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String: true] as CFDictionary
        if !AXIsProcessTrustedWithOptions(options) { open("Privacy_Accessibility") }
    }

    static func openPasteSettings() { open("Privacy_Pasteboard") }

    private static func open(_ anchor: String) {
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?\(anchor)") { NSWorkspace.shared.open(url) }
    }

    /// Synthesizes ⌘V. Needs Accessibility; without it the event is dropped.
    static func sendPaste() {
        let source = CGEventSource(stateID: .combinedSessionState)
        for down in [true, false] {
            let e = CGEvent(keyboardEventSource: source, virtualKey: CGKeyCode(kVK_ANSI_V), keyDown: down)
            e?.flags = .maskCommand
            e?.post(tap: .cghidEventTap)
        }
    }
}

/// "Launch at login" through SMAppService (the app itself, no helper).
enum LoginItem {
    struct State: Equatable { var on: Bool; var needsApproval: Bool }

    static var state: State {
        let s = SMAppService.mainApp.status
        return State(on: s == .enabled, needsApproval: s == .requiresApproval)
    }

    static func set(_ on: Bool) -> String? {
        let service = SMAppService.mainApp
        do {
            if on, service.status != .enabled { try service.register() }
            else if !on, service.status == .enabled || service.status == .requiresApproval { try service.unregister() }
        } catch { return error.localizedDescription }
        if on, state.needsApproval { SMAppService.openSystemSettingsLoginItems() }
        return nil
    }
}

/// The global shortcut, through Carbon's RegisterEventHotKey.
final class HotKey {
    private var ref: EventHotKeyRef?
    private var handler: EventHandlerRef?
    private let action: () -> Void

    init(action: @escaping () -> Void) {
        self.action = action
        var spec = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
        let me = Unmanaged.passUnretained(self).toOpaque()
        InstallEventHandler(GetApplicationEventTarget(), { _, _, user in
            guard let user else { return noErr }
            let hotKey = Unmanaged<HotKey>.fromOpaque(user).takeUnretainedValue()
            DispatchQueue.main.async { hotKey.action() }
            return noErr
        }, 1, &spec, me, &handler)
    }

    /// nil on success, otherwise why it didn't register.
    func register(_ spec: HotKeySpec) -> String? {
        if let ref { UnregisterEventHotKey(ref); self.ref = nil }
        if let clash = Self.systemShortcut(spec) { return "\(spec.label) is a macOS shortcut (\(clash)). Pick another or turn that one off in Keyboard settings." }
        var r: EventHotKeyRef?
        let id = EventHotKeyID(signature: OSType(0x5354_5348), id: 1) // 'STSH'
        let status = RegisterEventHotKey(spec.keyCode, spec.modifiers, id, GetApplicationEventTarget(), 0, &r)
        guard status == noErr, let r else {
            return status == eventHotKeyExistsErr ? "\(spec.label) is already taken by another app." : "\(spec.label) couldn't be registered (error \(status))."
        }
        ref = r
        return nil
    }

    private static func systemShortcut(_ spec: HotKeySpec) -> String? {
        var list: Unmanaged<CFArray>?
        guard CopySymbolicHotKeys(&list) == noErr, let all = list?.takeRetainedValue() as? [[String: Any]] else { return nil }
        let mask = cmdKey | shiftKey | optionKey | controlKey
        let hit = all.contains { k in
            (k[kHISymbolicHotKeyEnabled as String] as? Bool ?? false)
                && (k[kHISymbolicHotKeyCode as String] as? Int) == Int(spec.keyCode)
                && ((k[kHISymbolicHotKeyModifiers as String] as? Int ?? 0) & mask) == Int(spec.modifiers) & mask
        }
        return hit ? "System Settings › Keyboard › Shortcuts" : nil
    }

    static func carbonModifiers(_ flags: NSEvent.ModifierFlags) -> UInt32 {
        var m: UInt32 = 0
        if flags.contains(.command) { m |= UInt32(cmdKey) }
        if flags.contains(.shift) { m |= UInt32(shiftKey) }
        if flags.contains(.option) { m |= UInt32(optionKey) }
        if flags.contains(.control) { m |= UInt32(controlKey) }
        return m
    }

    static func label(_ event: NSEvent) -> String {
        let f = event.modifierFlags
        var s = ""
        if f.contains(.control) { s += "⌃" }
        if f.contains(.option) { s += "⌥" }
        if f.contains(.shift) { s += "⇧" }
        if f.contains(.command) { s += "⌘" }
        let named: [UInt16: String] = [49: "Space", 36: "↩", 48: "⇥", 51: "⌫", 123: "←", 124: "→", 125: "↓", 126: "↑"]
        return s + (named[event.keyCode] ?? (event.charactersIgnoringModifiers ?? "?").uppercased())
    }
}
