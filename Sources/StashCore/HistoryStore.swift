import Foundation

/// The history, in memory and sealed on disk.
///
/// Layout in `directory` (0700, excluded from Time Machine):
///   history.sealed        JSON index of every item, sealed with purpose "index"
///   images/<uuid>.sealed  one PNG per image item, sealed with purpose "image:<uuid>"
/// Every write goes through `writeSealed`; when the keychain can't provide a
/// key nothing is written and `status` says so.
public final class HistoryStore {
    public enum Status: Equatable {
        case ok
        /// The keychain is locked or refused; history stays in memory until it answers.
        case keychainUnavailable
        /// An existing file couldn't be opened with this key and was moved aside.
        case movedAside(String)
    }

    public enum AddResult: Equatable { case added, movedToTop, duplicate }

    public let directory: URL
    public let key: DataKey
    public private(set) var items: [ClipItem] = []
    /// Password-manager copies, newest first. Memory only: never sealed, never written.
    public private(set) var secrets: [ClipItem] = []
    /// File paths gathered to act on together. Saved in the sealed index.
    public private(set) var shelf: [String] = []
    public private(set) var status: Status = .ok
    public var onChange: (() -> Void)?

    private var loaded = false
    private var pendingSave: DispatchWorkItem?
    private let fm = FileManager.default

    var indexURL: URL { directory.appendingPathComponent("history.sealed") }
    var imagesURL: URL { directory.appendingPathComponent("images", isDirectory: true) }
    func imageURL(_ id: UUID) -> URL { imagesURL.appendingPathComponent(id.uuidString + ".sealed") }

    public init(directory: URL, key: DataKey) {
        self.directory = directory
        self.key = key
    }

    // MARK: Loading

    public func load() {
        guard let data = try? Data(contentsOf: indexURL) else {
            loaded = true
            return
        }
        switch key.open(data, purpose: "index") {
        case .success(let plain):
            let index = try? decoder.decode(Index.self, from: plain)
            merge(index?.items ?? [])
            shelf = Self.existing(unique((index?.shelf ?? []) + shelf))
            loaded = true
            status = .ok
            removeOrphanBlobs()
        case .failure(.keychainUnavailable):
            status = .keychainUnavailable
        case .failure:
            // No key, wrong key, or damaged: it can never be read. Keep it, out of the way.
            let aside = directory.appendingPathComponent("history.unreadable-\(Int(Date().timeIntervalSince1970)).sealed")
            try? fm.moveItem(at: indexURL, to: aside)
            status = .movedAside(aside.lastPathComponent)
            loaded = true
        }
    }

    private func merge(_ loadedItems: [ClipItem]) {
        var byDigest = Dictionary(loadedItems.map { ($0.digest, $0) }, uniquingKeysWith: { a, _ in a })
        for item in items { byDigest[item.digest] = item }
        items = byDigest.values.sorted { $0.lastCopied > $1.lastCopied }
    }

    // MARK: Changes

    @discardableResult
    public func add(_ c: Captured, source: SourceApp?, now: Date = Date()) -> AddResult {
        if let first = items.first, first.digest == c.digest { return .duplicate }
        if let i = items.firstIndex(where: { $0.digest == c.digest }) {
            var item = items.remove(at: i)
            item.lastCopied = now
            item.copies += 1
            if let source { item.sourceBundle = source.bundleID; item.sourceName = source.name }
            if c.rich != nil, item.kind == .text || item.kind == .rich { item.kind = .rich; item.rich = c.rich; item.richType = c.richType }
            items.insert(item, at: 0)
            changed()
            return .movedToTop
        }
        let item = ClipItem(id: UUID(), kind: c.kind, text: c.text, rich: c.rich, richType: c.richType, files: c.files,
                            image: c.image, digest: c.digest, firstCopied: now, lastCopied: now, copies: 1,
                            sourceBundle: source?.bundleID ?? c.sourceBundle, sourceName: source?.name, pinned: false)
        if let png = c.png {
            guard prepareDirectory(), writeSealed(png, purpose: "image:\(item.id.uuidString)", to: imageURL(item.id)) else {
                // Without a key an image can't be kept anywhere but memory; drop it rather than hold 10 MB.
                return .duplicate
            }
        }
        items.insert(item, at: 0)
        changed()
        return .added
    }

    /// Keeps a password-manager copy in memory. Re-copying one moves it up and restarts its timer.
    @discardableResult
    public func addSecret(_ c: Captured, source: SourceApp?, now: Date = Date()) -> AddResult {
        if let i = secrets.firstIndex(where: { $0.digest == c.digest }) {
            var item = secrets.remove(at: i)
            item.lastCopied = now
            item.copies += 1
            secrets.insert(item, at: 0)
            onChange?()
            return i == 0 ? .duplicate : .movedToTop
        }
        secrets.insert(ClipItem(id: UUID(), kind: .text, text: c.text, digest: c.digest, firstCopied: now, lastCopied: now, copies: 1,
                                sourceBundle: source?.bundleID ?? c.sourceBundle, sourceName: source?.name, pinned: false, secret: true), at: 0)
        onChange?()
        return .added
    }

    /// Drops password copies older than `maxAge` seconds.
    @discardableResult
    public func expireSecrets(maxAge: TimeInterval, now: Date = Date()) -> Int {
        let before = secrets.count
        secrets.removeAll { now.timeIntervalSince($0.lastCopied) >= maxAge }
        if secrets.count != before { onChange?() }
        return before - secrets.count
    }

    public func clearSecrets() {
        guard !secrets.isEmpty else { return }
        secrets = []
        onChange?()
    }

    // MARK: Shelf

    public func addToShelf(_ paths: [String]) {
        let next = unique(shelf + paths)
        guard next != shelf else { return }
        shelf = next
        changed()
    }

    public func removeFromShelf(_ path: String) {
        guard shelf.contains(path) else { return }
        shelf.removeAll { $0 == path }
        changed()
    }

    public func clearShelf() {
        guard !shelf.isEmpty else { return }
        shelf = []
        changed()
    }

    /// Drops shelf paths that no longer exist.
    public func pruneShelf() {
        let kept = Self.existing(shelf)
        guard kept != shelf else { return }
        shelf = kept
        changed()
    }

    private func unique(_ paths: [String]) -> [String] {
        var seen = Set<String>()
        return paths.filter { seen.insert($0).inserted }
    }

    private static func existing(_ paths: [String]) -> [String] {
        paths.filter { FileManager.default.fileExists(atPath: $0) }
    }

    /// Moves an item to the top without changing where it came from (a paste from Stash).
    public func touch(_ id: UUID, now: Date = Date()) {
        if let i = secrets.firstIndex(where: { $0.id == id }) {
            var item = secrets.remove(at: i)
            item.lastCopied = now
            secrets.insert(item, at: 0)
            onChange?()
            return
        }
        guard let i = items.firstIndex(where: { $0.id == id }) else { return }
        var item = items.remove(at: i)
        item.lastCopied = now
        items.insert(item, at: 0)
        changed()
    }

    public func togglePin(_ id: UUID) {
        guard let i = items.firstIndex(where: { $0.id == id }) else { return }
        items[i].pinned.toggle()
        changed()
    }

    public func remove(_ id: UUID) {
        if secrets.contains(where: { $0.id == id }) {
            secrets.removeAll { $0.id == id }
            onChange?()
            return
        }
        guard let i = items.firstIndex(where: { $0.id == id }) else { return }
        let item = items.remove(at: i)
        if item.image != nil { try? fm.removeItem(at: imageURL(item.id)) }
        changed()
    }

    /// Removes every unpinned item.
    public func clearUnpinned() {
        for item in items where !item.pinned && item.image != nil { try? fm.removeItem(at: imageURL(item.id)) }
        items.removeAll { !$0.pinned }
        secrets = []
        changed()
    }

    /// Deletes the whole data folder and the keychain key.
    @discardableResult
    public func forgetEverything() -> Bool {
        pendingSave?.cancel()
        items = []
        secrets = []
        shelf = []
        try? fm.removeItem(at: directory)
        let keyGone = key.delete()
        status = .ok
        loaded = true
        onChange?()
        return keyGone && !fm.fileExists(atPath: directory.path)
    }

    /// Applies the count, age and image-size limits. Pinned items never expire.
    @discardableResult
    public func expire(_ limits: Limits, now: Date = Date()) -> Int {
        var removed: [ClipItem] = []
        var unpinnedSeen = 0
        var keep: [ClipItem] = []
        let cutoff = limits.maxDays > 0 ? now.addingTimeInterval(-Double(limits.maxDays) * 86_400) : nil
        for item in items {
            if item.pinned { keep.append(item); continue }
            if let cutoff, item.lastCopied < cutoff { removed.append(item); continue }
            unpinnedSeen += 1
            if limits.maxItems > 0, unpinnedSeen > limits.maxItems { removed.append(item); continue }
            keep.append(item)
        }
        var imageBytes = keep.reduce(0) { $0 + ($1.image?.bytes ?? 0) }
        if limits.imageCapBytes > 0 {
            for item in keep.reversed() where imageBytes > limits.imageCapBytes {
                guard !item.pinned, let bytes = item.image?.bytes else { continue }
                imageBytes -= bytes
                removed.append(item)
                keep.removeAll { $0.id == item.id }
            }
        }
        guard !removed.isEmpty else { return 0 }
        for item in removed where item.image != nil { try? fm.removeItem(at: imageURL(item.id)) }
        items = keep
        changed()
        return removed.count
    }

    public func imageData(for item: ClipItem) -> Data? {
        guard item.image != nil, let sealed = try? Data(contentsOf: imageURL(item.id)),
              case .success(let png) = key.open(sealed, purpose: "image:\(item.id.uuidString)") else { return nil }
        return png
    }

    // MARK: Saving

    private func changed() {
        onChange?()
        scheduleSave()
    }

    public func scheduleSave() {
        pendingSave?.cancel()
        let work = DispatchWorkItem { [weak self] in self?.saveNow() }
        pendingSave = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.4, execute: work)
    }

    /// Seals and writes the index. Returns false when nothing was written.
    @discardableResult
    public func saveNow() -> Bool {
        pendingSave?.cancel()
        if !loaded {
            // Don't overwrite a history we haven't been able to read yet.
            load()
            guard loaded else { return false }
        }
        guard let plain = try? encoder.encode(Index(version: 1, items: items.filter { !$0.isSecret }, shelf: shelf)), prepareDirectory(),
              writeSealed(plain, purpose: "index", to: indexURL) else {
            status = .keychainUnavailable
            return false
        }
        if status == .keychainUnavailable { status = .ok }
        return true
    }

    private func writeSealed(_ plain: Data, purpose: String, to url: URL) -> Bool {
        guard let sealed = key.seal(plain, purpose: purpose) else { return false }
        do {
            try sealed.write(to: url, options: [.atomic])
            try fm.setAttributes([.posixPermissions: 0o600], ofItemAtPath: url.path)
            return true
        } catch {
            return false
        }
    }

    private func prepareDirectory() -> Bool {
        do {
            for dir in [directory, imagesURL] where !fm.fileExists(atPath: dir.path) {
                try fm.createDirectory(at: dir, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
            }
            var dir = directory
            var values = URLResourceValues()
            values.isExcludedFromBackup = true
            try dir.setResourceValues(values)
            return true
        } catch {
            return false
        }
    }

    private func removeOrphanBlobs() {
        let ids = Set(items.filter { $0.image != nil }.map { $0.id.uuidString + ".sealed" })
        for name in (try? fm.contentsOfDirectory(atPath: imagesURL.path)) ?? [] where !ids.contains(name) {
            try? fm.removeItem(at: imagesURL.appendingPathComponent(name))
        }
    }

    private struct Index: Codable { var version: Int; var items: [ClipItem]; var shelf: [String]? }
    private var encoder: JSONEncoder { let e = JSONEncoder(); e.dateEncodingStrategy = .secondsSince1970; return e }
    private var decoder: JSONDecoder { let d = JSONDecoder(); d.dateDecodingStrategy = .secondsSince1970; return d }
}
