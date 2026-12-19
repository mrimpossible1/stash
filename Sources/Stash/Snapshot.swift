import AppKit
import StashCore
import SwiftUI

/// `Stash --snapshot <dir>` renders the popover and Settings with demo data to
/// PNGs. It uses a temp folder, the ".test" keychain service and its own
/// defaults suite, so it never touches real history or settings.
enum Snapshot {
    static func run(to dir: URL) {
        let temp = FileManager.default.temporaryDirectory.appendingPathComponent("stash-snapshot-\(UUID().uuidString)")
        let key = DataKey(service: AppInfo.keychainService + ".test")
        let suite = "com.impossiblelabs.stash.snapshot"
        let defaults = UserDefaults(suiteName: suite)!
        defaults.removePersistentDomain(forName: suite)
        defer {
            key.delete()
            try? FileManager.default.removeItem(at: temp)
            defaults.removePersistentDomain(forName: suite)
        }
        let store = HistoryStore(directory: temp, key: key)
        store.load()
        let now = Date()
        var demo: [(c: Captured, source: SourceApp, ago: TimeInterval)] = []
        func add(_ c: Captured, _ app: String, _ name: String, _ ago: TimeInterval) {
            demo.append((c, SourceApp(bundleID: app, name: name), ago))
        }
        func text(_ s: String, kind: ClipKind = .text) -> Captured { Captured(kind: kind, text: s, digest: Capture.digest("text", s)) }

        add(text("Hotel confirmation 48213-KX, check-in after 3 pm"), "com.apple.mail", "Mail", 86_400 * 9)
        add(Captured(kind: .files, text: "/Users/alex/Documents/Talks/keynote-final.key", files: ["/Users/alex/Documents/Talks/keynote-final.key"],
                     digest: Capture.digest("files", "k")), "com.apple.finder", "Finder", 86_400 * 2)
        add(text("Pricing stays at $14 monthly, $36 quarterly, $96 annual. Lead with quarterly.", kind: .rich), "com.apple.Notes", "Notes", 3 * 3600)
        if let icon = NSWorkspace.shared.icon(forFile: "/System/Applications/Maps.app").tiffRepresentation,
           let png = NSBitmapImageRep(data: icon)?.representation(using: .png, properties: [:]) {
            add(Captured(kind: .image, text: "", png: png, image: ImageInfo(width: 512, height: 512, bytes: png.count),
                         digest: Capture.digest("image", "maps")), "com.apple.Preview", "Preview", 2 * 3600)
        }
        add(text("swift build -c release -j 4 --product Stash"), "com.mitchellh.ghostty", "Ghostty", 40 * 60)
        add(text("https://developer.apple.com/documentation/appkit/nspasteboard/accessbehavior", kind: .url), "com.apple.Safari", "Safari", 12 * 60)
        add(text("Can we move the Thursday call to 4:30? Something came up with the venue and I need an hour to sort it out."), "com.tinyspeck.slackmacgap", "Slack", 3 * 60)
        add(text("Gate B14, boarding 6:05, seat 22A"), "com.apple.MobileSMS", "Messages", 26 * 3600)
        add(text("brew install --cask ghostty"), "com.mitchellh.ghostty", "Ghostty", 5 * 3600)
        add(text("Thanks! I'll send the revised deck over tonight."), "com.apple.mail", "Mail", 95 * 60)
        add(text("https://github.com/mrimpossible1/stash/pulls", kind: .url), "com.google.Chrome", "Chrome", 70 * 60)
        add(text("let digest = SHA256.hash(data: plain)"), "com.todesktop.230313mzl4w4u92", "Cursor", 25 * 60)
        add(text("1600 Amphitheatre Pkwy, Mountain View, CA"), "com.apple.Maps", "Maps", 7 * 60)
        add(text("alex@example.com"), "com.apple.Safari", "Safari", 20)
        for d in demo.sorted(by: { $0.ago > $1.ago }) { store.add(d.c, source: d.source, now: now.addingTimeInterval(-d.ago)) }
        if let pinned = store.items.first(where: { $0.text.hasPrefix("Hotel") }) { store.togglePin(pinned.id) }
        _ = store.addSecret(Captured(kind: .text, text: "correct-horse-battery", digest: Capture.digest("secret", "demo")),
                        source: SourceApp(bundleID: "com.1password.1password", name: "1Password"), now: now.addingTimeInterval(-38))
        store.addToShelf(["/Users/alex/Documents/Talks/keynote-final.key", "/Users/alex/Movies/demo-clip.mp4",
                          "/Users/alex/Desktop/thumbnail-v3.png"])

        let model = AppModel(store: store, defaults: defaults)
        model.refresh()
        model.axTrusted = true
        model.access = .alwaysAllow
        model.showHints = false
        model.selection = model.rows.dropFirst().first?.id
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let popover = NSSize(width: 360, height: 480)
        func shot(_ theme: String, _ scheme: ColorScheme, _ name: String) {
            model.prefs.theme = theme
            render(PopoverView(model: model), scheme: scheme, size: popover, to: dir.appendingPathComponent(name))
        }
        shot("macos", .light, "stash-v4-popover-macos-light.png")
        model.copiedID = model.rows.dropFirst(3).first?.id
        shot("macos", .light, "stash-v4-popover-macos-copied.png")
        model.copiedID = nil
        shot("macos", .dark, "stash-v4-popover-macos-dark.png")
        model.showHints = true
        shot("parchment", .light, "stash-v4-popover-parchment.png")
        shot("editorial", .dark, "stash-v4-popover-editorial.png")

        model.prefs.theme = "macos"
        model.axTrusted = AXIsProcessTrusted()
        model.access = NSPasteboard.general.accessBehavior
        print("Wrote snapshots to \(dir.path)")
    }

    /// The system theme has no fill of its own (the popover's material shows
    /// through), so offscreen renders put the window background behind it.
    private static func render<V: View>(_ view: V, scheme: ColorScheme, size: NSSize, to url: URL) {
        let appearance = NSAppearance(named: scheme == .dark ? .darkAqua : .aqua)
        let host = NSHostingView(rootView: view.environment(\.colorScheme, scheme).background(Color(nsColor: .windowBackgroundColor)))
        host.frame = NSRect(origin: .zero, size: size)
        host.appearance = appearance
        let window = NSWindow(contentRect: host.frame, styleMask: [.borderless], backing: .buffered, defer: false)
        window.appearance = appearance
        window.contentView = host
        window.orderFrontRegardless()
        window.setFrameOrigin(NSPoint(x: -10_000, y: -10_000))
        RunLoop.main.run(until: Date().addingTimeInterval(0.6))
        host.layoutSubtreeIfNeeded()
        guard let rep = host.bitmapImageRepForCachingDisplay(in: host.bounds) else { return }
        host.cacheDisplay(in: host.bounds, to: rep)
        try? rep.representation(using: .png, properties: [:])?.write(to: url)
        window.orderOut(nil)
    }
}
