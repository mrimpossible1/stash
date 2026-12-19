import AppKit

/// Polls `changeCount` (there is no change notification) and feeds new copies
/// to the store. Excluded apps are checked before any contents are read.
public final class ClipboardMonitor {
    public enum Poll: Equatable {
        case unchanged, excluded(String), password, nothing, blocked
        case stored(HistoryStore.AddResult)
        case secret(HistoryStore.AddResult)
    }

    public let pasteboard: NSPasteboard
    public let store: HistoryStore
    public var excluded: () -> Set<String>
    /// The app that most likely made the copy; the frontmost one by default.
    public var frontmost: () -> SourceApp?
    /// False while macOS denies pasteboard reads.
    public var mayRead: () -> Bool = { true }
    /// "Remember password-manager copies briefly": keep them in memory instead of skipping.
    public var keepSecrets: () -> Bool = { false }
    /// "Add copied files to the Shelf automatically".
    public var autoShelf: () -> Bool = { false }
    public var afterCapture: (() -> Void)?

    private var lastChange: Int
    private var timer: Timer?

    public init(pasteboard: NSPasteboard, store: HistoryStore, excluded: @escaping () -> Set<String>,
                frontmost: @escaping () -> SourceApp? = ClipboardMonitor.frontmostApp) {
        self.pasteboard = pasteboard
        self.store = store
        self.excluded = excluded
        self.frontmost = frontmost
        lastChange = -1
    }

    public static func frontmostApp() -> SourceApp? {
        guard let app = NSWorkspace.shared.frontmostApplication, let id = app.bundleIdentifier else { return nil }
        return SourceApp(bundleID: id, name: app.localizedName)
    }

    public func start(interval: TimeInterval = 0.5) {
        timer?.invalidate()
        let t = Timer(timeInterval: interval, repeats: true) { [weak self] _ in self?.poll() }
        t.tolerance = 0.1
        RunLoop.main.add(t, forMode: .common)
        timer = t
    }

    public func stop() { timer?.invalidate(); timer = nil }

    /// Puts a history item back on the pasteboard (images as PNG, files as file
    /// URLs, rich text with its original data) and moves it to the top, the way
    /// a re-copy would, without the next poll adding it again.
    public func copyBack(_ item: ClipItem) {
        PasteboardWriter.write(item, image: item.kind == .image ? store.imageData(for: item) : nil, to: pasteboard)
        skipCurrent()
        store.touch(item.id)
    }

    /// Puts every shelf file on the pasteboard as file URLs.
    public func copyShelf() {
        PasteboardWriter.writeFiles(store.shelf, to: pasteboard)
        skipCurrent()
    }

    public func copyShelfPaths() {
        PasteboardWriter.writeText(store.shelf.joined(separator: "\n"), to: pasteboard)
        skipCurrent()
    }

    /// Skips whatever is on the pasteboard right now.
    public func skipCurrent() { lastChange = pasteboard.changeCount }

    @discardableResult
    public func poll() -> Poll {
        let count = pasteboard.changeCount
        guard count != lastChange else { return .unchanged }
        guard mayRead() else { return .blocked }
        lastChange = count
        let app = frontmost()
        let blocked = excluded()
        let types = pasteboard.types ?? []
        // Only the types are read before this decision, never the contents.
        let secret = Capture.isPasswordItem(types) && keepSecrets()
        // Password managers are excluded by default; with the setting on, their concealed
        // copies get through (to memory only). Apps the user added stay fully excluded.
        func isBlocked(_ id: String) -> Bool { blocked.contains(id) && !(secret && Preferences.defaultExcluded.contains(id)) }
        if let app, isBlocked(app.bundleID) { return .excluded(app.bundleID) }
        if Capture.isPasswordItem(types) && !secret { return .password }
        guard let captured = secret ? Capture.readSecret(pasteboard) : Capture.read(pasteboard) else { return .nothing }
        if let marked = captured.sourceBundle, isBlocked(marked) { return .excluded(marked) }
        var source = app
        if let marked = captured.sourceBundle, marked != app?.bundleID {
            let name = NSWorkspace.shared.urlForApplication(withBundleIdentifier: marked).map { FileManager.default.displayName(atPath: $0.path) }
            source = SourceApp(bundleID: marked, name: name?.replacingOccurrences(of: ".app", with: ""))
        }
        if secret {
            let result = store.addSecret(captured, source: source)
            return .secret(result)
        }
        let result = store.add(captured, source: source)
        if captured.kind == .files, autoShelf(), let files = captured.files { store.addToShelf(files) }
        afterCapture?()
        return .stored(result)
    }
}
