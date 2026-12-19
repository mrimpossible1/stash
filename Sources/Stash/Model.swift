import AppKit
import StashCore
import SwiftUI

/// State shared by the popover and the Settings window.
final class AppModel: ObservableObject {
    let store: HistoryStore
    let search: ClipSearch = PlainTextSearch()
    @Published var prefs: Preferences { didSet { if prefs != oldValue { prefs.save(defaults); onPrefs?(oldValue) } } }
    @Published var query = "" { didSet { refresh(); selection = rows.first?.id } }
    @Published private(set) var rows: [ClipItem] = []
    @Published var selection: UUID?
    @Published var axTrusted = AXIsProcessTrusted()
    @Published var access: NSPasteboard.AccessBehavior = .default
    @Published var needsExplainer = false
    @Published var hotKeyProblem: String?
    @Published var storeStatus: HistoryStore.Status = .ok
    @Published var focusToken = 0
    @Published var loginItem = LoginItem.state
    /// Keyboard hints show for the first few opens in themes that hide them later.
    @Published var showHints = true
    /// The row showing the brief "Copied" confirmation.
    @Published var copiedID: UUID?
    @Published private(set) var shelf: [String] = []
    /// ⌥ held: the selected password row shows its text.
    @Published var revealing = false

    var theme: StashTheme { StashTheme.named(prefs.theme) }

    var onPrefs: ((Preferences) -> Void)?
    var onPaste: ((ClipItem) -> Void)?
    var onCopy: ((ClipItem) -> Void)?
    var onOpenSettings: (() -> Void)?
    var onExplained: (() -> Void)?
    var onShelfCopy: (() -> Void)?
    var onShelfCopyPaths: (() -> Void)?
    let defaults: UserDefaults
    let images = ImageCache()

    init(store: HistoryStore, defaults: UserDefaults = .standard) {
        self.store = store
        self.defaults = defaults
        prefs = Preferences.load(defaults)
        images.store = store
    }

    func refresh() {
        let all = store.items
        // Passwords are never searched: they show only in the unfiltered list.
        rows = (query.isEmpty ? store.secrets : []) + search.search(query, in: all.filter(\.pinned) + all.filter { !$0.pinned })
        shelf = store.shelf
        storeStatus = store.status
        if let selection, !rows.contains(where: { $0.id == selection }) { self.selection = rows.first?.id }
        if selection == nil { selection = rows.first?.id }
    }

    func willShow() {
        query = ""
        refresh()
        selection = rows.first?.id
        axTrusted = AXIsProcessTrusted()
        access = NSPasteboard.general.accessBehavior
        loginItem = LoginItem.state
        let opens = defaults.integer(forKey: "PopoverOpens") + 1
        defaults.set(opens, forKey: "PopoverOpens")
        showHints = opens <= 5
        focusToken += 1
    }

    func move(_ delta: Int) {
        guard !rows.isEmpty else { return }
        let i = rows.firstIndex { $0.id == selection } ?? -1
        selection = rows[max(0, min(rows.count - 1, i + delta))].id
    }

    var selectedItem: ClipItem? { rows.first { $0.id == selection } }

    func pasteSelected() { if let item = selectedItem { onPaste?(item) } }
    func pick(_ n: Int) { if n < rows.count { onPaste?(rows[n]) } }
    func togglePinSelected() {
        guard let item = selectedItem, !item.isSecret else { return }
        store.togglePin(item.id)
        refresh()
    }

    func addToShelf(_ item: ClipItem) {
        guard item.kind == .files, let files = item.files else { return }
        store.addToShelf(files)
    }

    func addSelectedToShelf() { if let item = selectedItem { addToShelf(item) } }

    func revealShelf() {
        NSWorkspace.shared.activateFileViewerSelecting(shelf.map { URL(fileURLWithPath: $0) })
    }
    func deleteSelected() {
        guard let id = selection, let i = rows.firstIndex(where: { $0.id == id }) else { return }
        let next = rows.indices.contains(i + 1) ? rows[i + 1].id : (i > 0 ? rows[i - 1].id : nil)
        store.remove(id)
        selection = next
        refresh()
    }
}

final class ImageCache {
    weak var store: HistoryStore?
    private let cache = NSCache<NSUUID, NSImage>()
    func image(for item: ClipItem) -> NSImage? {
        if let hit = cache.object(forKey: item.id as NSUUID) { return hit }
        guard let data = store?.imageData(for: item), let image = NSImage(data: data) else { return nil }
        cache.setObject(image, forKey: item.id as NSUUID)
        return image
    }
}

enum Format {
    static func age(_ date: Date, now: Date = Date()) -> String {
        let s = now.timeIntervalSince(date)
        if s < 60 { return "now" }
        if s < 3600 { return "\(Int(s / 60))m" }
        if s < 86_400 { return "\(Int(s / 3600))h" }
        let f = DateFormatter()
        f.dateFormat = s < 6 * 86_400 ? "EEE" : "MMM d"
        return f.string(from: date)
    }

    static func bytes(_ n: Int) -> String { ByteCountFormatter.string(fromByteCount: Int64(n), countStyle: .file) }

    static func kindLabel(_ item: ClipItem) -> String {
        if item.isSecret { return "Password" }
        switch item.kind {
        case .text: return "Text"
        case .rich: return "Rich text"
        case .url: return "Link"
        case .image: return item.image.map { "Image, \($0.width)×\($0.height), \(bytes($0.bytes))" } ?? "Image"
        case .files: return (item.files?.count ?? 0) == 1 ? "File" : "\(item.files?.count ?? 0) files"
        }
    }

    static func symbol(_ kind: ClipKind) -> String {
        switch kind {
        case .text: return "text.alignleft"
        case .rich: return "textformat"
        case .url: return "link"
        case .image: return "photo"
        case .files: return "doc"
        }
    }

    /// One or two lines of preview with runs of whitespace collapsed.
    static func preview(_ text: String) -> String {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        let lines = trimmed.split(whereSeparator: \.isNewline).prefix(3).map { $0.trimmingCharacters(in: .whitespaces) }
        return String(lines.joined(separator: "  ").prefix(300))
    }

    static let mask = String(repeating: "•", count: 10)

    /// "40s left" for a password row.
    static func secretTimeLeft(_ item: ClipItem, seconds: Int, now: Date = Date()) -> String {
        let left = max(0, Double(seconds) - now.timeIntervalSince(item.lastCopied))
        return left < 60 ? "\(Int(left.rounded(.up)))s left" : "\(Int((left / 60).rounded(.up)))m left"
    }
}
