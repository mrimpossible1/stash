import Foundation

/// Names and places. The display name comes from `CFBundleName` in
/// app/Info.plist (build-app.sh reads the same key to name the bundle);
/// `fallbackName` only covers unbundled runs such as the self-test.
public enum AppInfo {
    public static let fallbackName = "Stash"
    public static let fallbackBundleID = "com.impossiblelabs.stash"

    public static var name: String {
        (Bundle.main.object(forInfoDictionaryKey: "CFBundleName") as? String).flatMap { $0.isEmpty ? nil : $0 } ?? fallbackName
    }

    public static var bundleID: String { Bundle.main.bundleIdentifier ?? fallbackBundleID }

    /// Keychain service for the history key. Tests append ".test".
    public static let keychainService = "Stash Data"

    /// ~/Library/Application Support/Stash/
    public static var dataDirectory: URL {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent(name, isDirectory: true)
    }
}
