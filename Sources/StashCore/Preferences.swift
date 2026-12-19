import Foundation

public struct HotKeySpec: Codable, Equatable {
    public var keyCode: UInt32
    /// Carbon modifier flags (cmdKey | shiftKey …).
    public var modifiers: UInt32
    public var label: String
    /// ⇧⌘V: kVK_ANSI_V = 9, cmdKey = 0x100, shiftKey = 0x200.
    public static let standard = HotKeySpec(keyCode: 9, modifiers: 0x100 | 0x200, label: "⇧⌘V")
    public init(keyCode: UInt32, modifiers: UInt32, label: String) { self.keyCode = keyCode; self.modifiers = modifiers; self.label = label }
}

/// Settings. Nothing in here is sensitive, so it lives in UserDefaults.
public struct Preferences: Codable, Equatable {
    /// 0 turns a limit off.
    public var maxItems = 500
    public var maxDays = 30
    public var imageCapMB = 500
    public var excludedApps: [String] = Preferences.defaultExcluded
    public var hotKey = HotKeySpec.standard
    /// "macos", "parchment" or "editorial".
    public var theme = "macos"
    /// Keep password-manager copies in memory (masked) instead of skipping them.
    public var rememberSecrets = false
    public var secretSeconds = 90
    public var autoShelf = false

    public init() {}

    public static let defaultExcluded = [
        "com.1password.1password", "com.agilebits.onepassword7", "com.agilebits.onepassword-osx",
        "com.bitwarden.desktop", "com.lastpass.LastPass", "com.dashlane.dashlanephonefinal",
        "org.keepassxc.keepassxc", "com.keepassium.mac", "com.markmcguill.strongbox.mac",
        "com.keepersecurity.passwordmanager", "in.sinew.Enpass-Desktop", "me.proton.pass.electron",
        "com.apple.Passwords", "com.apple.keychainaccess",
    ]

    public var limits: Limits { Limits(maxItems: maxItems, maxDays: maxDays, imageCapBytes: imageCapMB * 1024 * 1024) }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        maxItems = try c.decodeIfPresent(Int.self, forKey: .maxItems) ?? 500
        maxDays = try c.decodeIfPresent(Int.self, forKey: .maxDays) ?? 30
        imageCapMB = try c.decodeIfPresent(Int.self, forKey: .imageCapMB) ?? 500
        excludedApps = try c.decodeIfPresent([String].self, forKey: .excludedApps) ?? Preferences.defaultExcluded
        hotKey = try c.decodeIfPresent(HotKeySpec.self, forKey: .hotKey) ?? .standard
        theme = try c.decodeIfPresent(String.self, forKey: .theme) ?? "macos"
        rememberSecrets = try c.decodeIfPresent(Bool.self, forKey: .rememberSecrets) ?? false
        secretSeconds = try c.decodeIfPresent(Int.self, forKey: .secretSeconds) ?? 90
        autoShelf = try c.decodeIfPresent(Bool.self, forKey: .autoShelf) ?? false
    }

    static let key = "Preferences"

    public static func load(_ defaults: UserDefaults = .standard) -> Preferences {
        guard let data = defaults.data(forKey: key), let p = try? JSONDecoder().decode(Preferences.self, from: data) else { return Preferences() }
        return p
    }

    public func save(_ defaults: UserDefaults = .standard) {
        if let data = try? JSONEncoder().encode(self) { defaults.set(data, forKey: Self.key) }
    }
}

public struct Limits: Equatable {
    public var maxItems: Int
    public var maxDays: Int
    public var imageCapBytes: Int
    public init(maxItems: Int, maxDays: Int, imageCapBytes: Int) { self.maxItems = maxItems; self.maxDays = maxDays; self.imageCapBytes = imageCapBytes }
}
