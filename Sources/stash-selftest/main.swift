import AppKit
import StashCore

// Self-tests for StashCore. They use a private named pasteboard (never the
// general one, so the real clipboard is untouched and macOS's paste-access
// prompt never fires), a temp data folder, and the "Stash Data.test" keychain
// service, never the real one.

var failures = 0
func check(_ ok: Bool, _ what: String) {
    print(ok ? "  ok   \(what)" : "  FAIL \(what)")
    if !ok { failures += 1 }
}
func section(_ name: String) { print("\n\(name)") }

let testService = AppInfo.keychainService + ".test"
precondition(testService == "Stash Data.test")
let root = FileManager.default.temporaryDirectory.appendingPathComponent("stash-selftest-\(UUID().uuidString)")
let dataDir = root.appendingPathComponent("Stash", isDirectory: true)
let key = DataKey(service: testService)
key.delete()

let pb = NSPasteboard(name: NSPasteboard.Name("com.impossiblelabs.stash.selftest"))
defer { pb.releaseGlobally() }

func makeStore() -> HistoryStore { let s = HistoryStore(directory: dataDir, key: key); s.load(); return s }
func text(_ s: String) -> Captured { Captured(kind: .text, text: s, digest: Capture.digest("text", s)) }
func png(_ w: Int, _ h: Int) -> Data {
    let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: w, pixelsHigh: h, bitsPerSample: 8, samplesPerPixel: 4,
                               hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
    for x in 0..<w { for y in 0..<h { rep.setColor(NSColor(deviceRed: CGFloat(x % 7) / 7, green: CGFloat(y % 5) / 5, blue: 0.4, alpha: 1), atX: x, y: y) } }
    return rep.representation(using: .png, properties: [:])!
}
func filesContain(_ needle: Data, under dir: URL) -> [String] {
    guard let e = FileManager.default.enumerator(at: dir, includingPropertiesForKeys: nil) else { return [] }
    return e.compactMap { $0 as? URL }.filter { (try? Data(contentsOf: $0))?.range(of: needle) != nil }.map(\.lastPathComponent)
}
func grep(_ needle: String, _ dir: URL) -> Int32 {
    let p = Process()
    p.executableURL = URL(fileURLWithPath: "/usr/bin/grep")
    p.arguments = ["-r", "-a", "-q", needle, dir.path]
    try? p.run(); p.waitUntilExit()
    return p.terminationStatus // 1 = no match
}

// MARK: Encryption

section("Encryption round trip")
do {
    let plain = Data("hello stash \(UUID())".utf8)
    let sealed = key.seal(plain, purpose: "t")
    check(sealed != nil && DataKey.isSealed(sealed!), "seal produces a sealed blob")
    check(sealed.map { key.open($0, purpose: "t") } == .success(plain), "open returns the plaintext")
    check(sealed.map { key.open($0, purpose: "other") } == .failure(.wrongKeyOrDamaged), "another purpose can't open it")
    var tampered = sealed!; tampered[tampered.count - 3] ^= 0xFF
    check(key.open(tampered, purpose: "t") == .failure(.wrongKeyOrDamaged), "a flipped byte is rejected")
    check(key.open(plain, purpose: "t") == .failure(.notSealed), "plaintext is never accepted as sealed")

    let marker = "ROUNDTRIP-\(UUID().uuidString)"
    let store = makeStore()
    store.add(text(marker), source: nil)
    let image = png(40, 30)
    store.add(Captured(kind: .image, text: "", png: image, image: ImageInfo(width: 40, height: 30, bytes: image.count),
                       digest: Capture.digest("image", "img1")), source: nil)
    check(store.saveNow(), "store saves")
    check(filesContain(Data(marker.utf8), under: dataDir).isEmpty, "the text isn't on disk in the clear")
    let files = FileManager.default.enumerator(at: dataDir, includingPropertiesForKeys: [.isRegularFileKey])!
        .compactMap { $0 as? URL }.filter { (try? $0.resourceValues(forKeys: [.isRegularFileKey]).isRegularFile) == true }
    check(!files.isEmpty && files.allSatisfy { DataKey.isSealed((try? Data(contentsOf: $0)) ?? Data()) }, "every file in the data folder is sealed (\(files.count) files)")
    let reloaded = makeStore()
    check(reloaded.items.map(\.text).contains(marker), "a fresh store reads the text back")
    check(reloaded.items.first(where: { $0.kind == .image }).flatMap { reloaded.imageData(for: $0) } == image, "a fresh store reads the image back")
    let excludedFromBackup = (try? dataDir.resourceValues(forKeys: [.isExcludedFromBackupKey]).isExcludedFromBackup) ?? false
    check(excludedFromBackup == true, "data folder is excluded from Time Machine")
    let perms = (try? FileManager.default.attributesOfItem(atPath: dataDir.path)[.posixPermissions] as? Int) ?? 0
    check(perms == 0o700, "data folder is 0700")
    reloaded.clearUnpinned(); reloaded.saveNow()
}

// MARK: Passwords

section("Password-manager items are not captured")
do {
    let store = makeStore()
    let before = store.items.count
    let monitor = ClipboardMonitor(pasteboard: pb, store: store, excluded: { [] }, frontmost: { SourceApp(bundleID: "com.example.browser", name: "Browser") })
    var secrets: [String] = []
    for marker in Capture.passwordMarkers.sorted() {
        let secret = "PW-\(UUID().uuidString)"
        secrets.append(secret)
        pb.clearContents()
        pb.setString(secret, forType: .string)
        pb.setData(Data(), forType: NSPasteboard.PasteboardType(marker))
        check(monitor.poll() == .password, "\(marker) is skipped")
    }
    check(store.items.count == before && !store.items.contains { secrets.contains($0.text) }, "nothing reached the store")
    store.saveNow()
    check(secrets.allSatisfy { grep($0, dataDir) == 1 && grep($0, root) == 1 }, "grep finds no secret in the store file or data folder")
    pb.clearContents(); pb.setString("ordinary \(UUID())", forType: .string)
    check(monitor.poll() == .stored(.added), "an unmarked copy right after is captured")
    store.clearUnpinned(); store.saveNow()
}

section("Remembered passwords stay in memory")
do {
    let store = makeStore()
    let monitor = ClipboardMonitor(pasteboard: pb, store: store, excluded: { Set(Preferences.defaultExcluded) },
                                   frontmost: { SourceApp(bundleID: "com.1password.1password", name: "1Password") })
    monitor.keepSecrets = { true }
    let secret = "PW-\(UUID().uuidString)"
    pb.clearContents()
    pb.setString(secret, forType: .string)
    pb.setData(Data(), forType: Capture.concealedType)
    check(monitor.poll() == .secret(.added), "a concealed copy from a default-excluded password manager is kept")
    check(store.secrets.first?.text == secret && store.secrets.first?.isSecret == true, "it's a secret, with its source")
    check(!store.items.contains { $0.text == secret }, "it isn't in the saved history")
    check(PlainTextSearch().search(String(secret.prefix(12)), in: store.items).isEmpty, "search over history can't find it")
    store.add(text("ordinary next to secret"), source: nil)
    store.saveNow()
    check(grep(secret, dataDir) == 1 && grep(secret, root) == 1, "grep finds it nowhere on disk after a save")
    check(!makeStore().items.contains { $0.isSecret }, "a fresh store loads no secrets")

    store.togglePin(store.secrets[0].id)
    check(store.secrets.first?.pinned == false, "a secret can't be pinned")
    pb.clearContents(); pb.setString("something else", forType: .string)
    monitor.poll()
    monitor.copyBack(store.secrets[0])
    check(pb.string(forType: .string) == secret && pb.types?.contains(Capture.concealedType) == true, "copying it back marks it concealed again")
    check(monitor.poll() == .unchanged, "and it isn't captured again")

    check(store.expireSecrets(maxAge: 90, now: Date().addingTimeInterval(30)) == 0 && store.secrets.count == 1, "it survives before its time")
    check(store.expireSecrets(maxAge: 90, now: Date().addingTimeInterval(91)) == 1 && store.secrets.isEmpty, "and is forgotten after")

    pb.clearContents(); pb.setString(secret + "b", forType: .string); pb.setData(Data(), forType: Capture.concealedType)
    monitor.poll()
    store.clearUnpinned()
    check(store.secrets.isEmpty, "clearing history clears secrets")

    monitor.keepSecrets = { false }
    pb.clearContents(); pb.setString(secret + "c", forType: .string); pb.setData(Data(), forType: Capture.concealedType)
    check(monitor.poll() == .excluded("com.1password.1password") && store.secrets.isEmpty, "with the setting off, the password manager is excluded again")
    store.clearUnpinned(); store.saveNow()
}

section("Shelf")
do {
    let store = makeStore()
    let a = "/Applications/Safari.app", b = "/System/Applications/Calculator.app"
    let gone = root.appendingPathComponent("not-there-\(UUID().uuidString).txt").path
    store.addToShelf([a, b, a])
    check(store.shelf == [a, b], "adding keeps order and skips duplicates")
    store.addToShelf([gone])
    store.saveNow()
    check(makeStore().shelf == [a, b], "the shelf persists, minus files that don't exist")
    check(grep("Calculator.app", dataDir) == 1, "shelf paths are sealed on disk")
    store.pruneShelf()
    check(store.shelf == [a, b], "pruning drops a missing file in memory")
    let monitor = ClipboardMonitor(pasteboard: pb, store: store, excluded: { [] }, frontmost: { nil })
    monitor.copyShelf()
    let urls = pb.readObjects(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) as? [URL]
    check(urls?.map(\.path) == [a, b], "Copy all puts every file on the pasteboard")
    check(monitor.poll() == .unchanged, "without capturing them as a new item")
    monitor.copyShelfPaths()
    check(pb.string(forType: .string) == "\(a)\n\(b)", "Copy paths puts them as text, one per line")
    store.removeFromShelf(a)
    check(store.shelf == [b], "remove takes one out")
    monitor.autoShelf = { true }
    pb.clearContents(); pb.writeObjects([NSURL(fileURLWithPath: a)])
    monitor.poll()
    check(store.shelf == [b, a], "with auto-shelf on, copied files join the shelf")
    store.clearShelf()
    store.saveNow()
    check(store.shelf.isEmpty && makeStore().shelf.isEmpty, "clear empties it on disk too")
    store.clearUnpinned(); store.saveNow()
}

// MARK: Expiry

section("Expiry")
do {
    let store = makeStore()
    let now = Date()
    for i in 0..<10 { store.add(text("count \(i)"), source: nil, now: now.addingTimeInterval(Double(i))) }
    store.togglePin(store.items.last!.id) // "count 0", the oldest
    store.expire(Limits(maxItems: 5, maxDays: 0, imageCapBytes: 0), now: now)
    check(store.items.filter { !$0.pinned }.map(\.text) == (5..<10).reversed().map { "count \($0)" }, "count limit keeps the newest 5 unpinned")
    check(store.items.contains { $0.pinned && $0.text == "count 0" }, "a pinned item survives the count limit")
    store.clearUnpinned()
    store.togglePin(store.items[0].id)

    store.add(text("fresh"), source: nil, now: now.addingTimeInterval(-86_400 * 29))
    store.add(text("stale"), source: nil, now: now.addingTimeInterval(-86_400 * 31))
    let stalePinned = store.add(text("stale pinned"), source: nil, now: now.addingTimeInterval(-86_400 * 60))
    _ = stalePinned
    store.togglePin(store.items.first { $0.text == "stale pinned" }!.id)
    store.expire(Limits(maxItems: 0, maxDays: 30, imageCapBytes: 0), now: now)
    let texts = Set(store.items.map(\.text))
    check(texts.contains("fresh") && !texts.contains("stale"), "age limit drops items older than 30 days")
    check(texts.contains("stale pinned"), "a pinned item survives the age limit")

    store.add(text("a"), source: nil, now: now.addingTimeInterval(1))
    store.add(text("b"), source: nil, now: now.addingTimeInterval(2))
    store.add(text("c"), source: nil, now: now.addingTimeInterval(3))
    store.expire(Limits(maxItems: 2, maxDays: 30, imageCapBytes: 0), now: now.addingTimeInterval(4))
    check(store.items.filter { !$0.pinned }.map(\.text) == ["c", "b"], "whichever limit hits first wins (count here)")
    store.clearUnpinned()
    for item in store.items { store.togglePin(item.id) }
    store.clearUnpinned()

    var ids: [String] = []
    for i in 0..<4 {
        let data = png(60 + i, 60)
        ids.append("img\(i)")
        store.add(Captured(kind: .image, text: "", png: data, image: ImageInfo(width: 60 + i, height: 60, bytes: 1000),
                           digest: Capture.digest("image", "cap\(i)")), source: nil, now: now.addingTimeInterval(Double(i)))
    }
    let oldest = store.items.last!
    store.togglePin(store.items[2].id) // second-oldest image is pinned
    store.expire(Limits(maxItems: 0, maxDays: 0, imageCapBytes: 2500), now: now)
    check(store.items.count == 2 && !store.items.contains { $0.id == oldest.id }, "image cap removes the oldest unpinned images first")
    check(store.items.contains { $0.pinned }, "a pinned image survives the image cap")
    check(!FileManager.default.fileExists(atPath: dataDir.appendingPathComponent("images/\(oldest.id.uuidString).sealed").path), "an expired image's blob is deleted")
    for item in store.items where item.pinned { store.togglePin(item.id) }
    store.clearUnpinned(); store.saveNow()
}

// MARK: Dedupe

section("Dedupe")
do {
    let store = makeStore()
    check(store.add(text("same"), source: nil) == .added, "first copy is added")
    check(store.add(text("same"), source: nil) == .duplicate && store.items.count == 1, "an identical consecutive copy is ignored")
    store.add(text("other"), source: nil)
    check(store.add(text("same"), source: nil) == .movedToTop, "re-copying an older item moves it")
    check(store.items.map(\.text) == ["same", "other"] && store.items[0].copies == 2, "it's on top, once, with its copy count")
    store.clearUnpinned(); store.saveNow()
}

// MARK: Click to copy

section("Click to copy")
do {
    let store = makeStore()
    let monitor = ClipboardMonitor(pasteboard: pb, store: store, excluded: { [] }, frontmost: { nil })
    let rtf = try! NSAttributedString(string: "styled old", attributes: [.font: NSFont.boldSystemFont(ofSize: 12)])
        .data(from: NSRange(location: 0, length: 10), documentAttributes: [.documentType: NSAttributedString.DocumentType.rtf])
    store.add(Captured(kind: .rich, text: "styled old", rich: rtf, richType: NSPasteboard.PasteboardType.rtf.rawValue,
                       digest: Capture.digest("text", "styled old")), source: SourceApp(bundleID: "com.apple.TextEdit", name: "TextEdit"))
    let image = png(12, 8)
    store.add(Captured(kind: .image, text: "", png: image, image: ImageInfo(width: 12, height: 8, bytes: image.count),
                       digest: Capture.digest("image", "click")), source: nil)
    store.add(text("middle"), source: nil)
    store.add(text("newest"), source: nil)
    let old = store.items.first { $0.text == "styled old" }!
    monitor.copyBack(old)
    check(store.items.first?.id == old.id && store.items.count == 4, "the clicked item moves to the top, no duplicate")
    check(store.items.first?.sourceName == "TextEdit", "it keeps its original source app")
    check(pb.string(forType: .string) == "styled old" && pb.data(forType: .rtf) == rtf, "rich text goes back with its original RTF")
    check(monitor.poll() == .unchanged && store.items.count == 4, "the next poll doesn't capture it again")
    monitor.copyBack(store.items.first { $0.kind == .image }!)
    check(pb.data(forType: .png) == image && store.items.first?.kind == .image, "an image goes back as PNG and moves up")
    store.add(Captured(kind: .files, text: "/Applications/Safari.app", files: ["/Applications/Safari.app"], digest: Capture.digest("files", "s")), source: nil)
    store.add(text("after files"), source: nil)
    monitor.copyBack(store.items.first { $0.kind == .files }!)
    let urls = pb.readObjects(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) as? [URL]
    check(urls?.map(\.path) == ["/Applications/Safari.app"], "files go back as file URLs")
    store.clearUnpinned(); store.saveNow()
}

// MARK: Excluded apps

section("Excluded apps")
do {
    let store = makeStore()
    var front = SourceApp(bundleID: "com.bitwarden.desktop", name: "Bitwarden")
    let monitor = ClipboardMonitor(pasteboard: pb, store: store, excluded: { Set(Preferences.defaultExcluded) }, frontmost: { front })
    pb.clearContents(); pb.setString("from a password manager", forType: .string)
    check(monitor.poll() == .excluded("com.bitwarden.desktop") && store.items.isEmpty, "a copy made in an excluded app is ignored")
    front = SourceApp(bundleID: "com.apple.TextEdit", name: "TextEdit")
    pb.clearContents(); pb.setString("marked source", forType: .string)
    pb.setString("com.apple.keychainaccess", forType: Capture.sourceType)
    check(monitor.poll() == .excluded("com.apple.keychainaccess") && store.items.isEmpty, "an org.nspasteboard.source marker naming an excluded app is ignored")
    pb.clearContents(); pb.setString("normal", forType: .string)
    check(monitor.poll() == .stored(.added) && store.items.first?.sourceName == "TextEdit", "other apps are captured with their name")
    check(monitor.poll() == .unchanged, "no change, no read")
    store.clearUnpinned(); store.saveNow()
}

// MARK: Capture kinds

section("Capture kinds")
do {
    pb.clearContents(); pb.setString("https://example.com/a?b=1", forType: .string)
    check(Capture.read(pb)?.kind == .url, "a URL string is a URL")
    pb.clearContents()
    let rtf = NSAttributedString(string: "bold words", attributes: [.font: NSFont.boldSystemFont(ofSize: 12)])
    pb.writeObjects([rtf])
    let rich = Capture.read(pb)
    check(rich?.kind == .rich && rich?.text == "bold words" && rich?.rich != nil, "rich text keeps plain text and the original")
    pb.clearContents(); pb.writeObjects([NSURL(fileURLWithPath: "/Applications/Safari.app")])
    check(Capture.read(pb)?.files == ["/Applications/Safari.app"], "files are kept as paths")
    pb.clearContents(); pb.setData(png(20, 10), forType: .png)
    let img = Capture.read(pb)
    check(img?.kind == .image && img?.image?.width == 20, "a PNG is an image")
    pb.clearContents(); pb.setString("   \n", forType: .string)
    check(Capture.read(pb) == nil, "whitespace-only text is skipped")
    let search = PlainTextSearch()
    let items = makeStore().items
    _ = items
    let sample = [ClipItem(id: UUID(), kind: .text, text: "Café menu", digest: "1", firstCopied: Date(), lastCopied: Date(), copies: 1, pinned: false),
                  ClipItem(id: UUID(), kind: .text, text: "other", digest: "2", firstCopied: Date(), lastCopied: Date(), copies: 1, pinned: false)]
    check(search.search("cafe MEN", in: sample).count == 1, "plain search is case- and accent-insensitive, all terms")
}

// MARK: Forget everything

section("Forget everything")
do {
    let store = makeStore()
    store.add(text("to be forgotten"), source: nil)
    store.saveNow()
    check(FileManager.default.fileExists(atPath: dataDir.appendingPathComponent("history.sealed").path) && key.exists, "there's a file and a key first")
    check(store.forgetEverything(), "forgetEverything reports success")
    check(!FileManager.default.fileExists(atPath: dataDir.path), "the data folder is gone")
    check(!key.exists, "the test keychain key is gone")
    check(DataKey(service: testService).lookup().isMissing, "a fresh lookup also finds no key")
}

extension DataKey.Lookup { var isMissing: Bool { if case .missing = self { return true } else { return false } } }

key.delete()
try? FileManager.default.removeItem(at: root)
print(failures == 0 ? "\nAll self-tests passed." : "\n\(failures) self-test(s) FAILED.")
exit(failures == 0 ? 0 : 1)
