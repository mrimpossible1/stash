import AppKit
import StashCore
import SwiftUI

struct PopoverView: View {
    @ObservedObject var model: AppModel

    var body: some View {
        PopoverContent(model: model).stashTheme(model.theme)
    }
}

private struct PopoverContent: View {
    @ObservedObject var model: AppModel
    @Environment(\.stashTheme) private var t
    @FocusState private var searchFocused: Bool

    var body: some View {
        VStack(spacing: 0) {
            if t.brandHeader { header }
            searchField
            banners
            if !model.needsExplainer && !model.shelf.isEmpty { ShelfView(model: model) }
            if model.needsExplainer {
                PasteboardExplainer(model: model)
            } else if model.rows.isEmpty {
                emptyState
            } else {
                list
            }
            footer
        }
        .frame(width: 360, height: 480)
        .background(background)
        .foregroundStyle(t.ink)
        .tint(t.accent)
        .onChange(of: model.focusToken) { searchFocused = true }
        .onAppear { searchFocused = true }
    }

    @ViewBuilder private var background: some View {
        if let fill = t.fill {
            ZStack {
                Rectangle().fill(.ultraThickMaterial)
                fill
            }
        } else if let paper = t.paper {
            ZStack {
                paper
                if let glow = t.glow {
                    RadialGradient(colors: [glow, .clear], center: UnitPoint(x: 0.85, y: 0.05), startRadius: 0, endRadius: 260)
                }
            }
        }
    }

    private var header: some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Text(AppInfo.name)
                .font(t.metaCaps ? t.text(21).italic() : t.text(19, .semibold))
                .tracking(-0.2)
            Text(t.metaString(summary)).font(t.meta(12)).tracking(t.metaTracking).foregroundStyle(t.ink3)
            Spacer()
            settingsButton
        }
        .padding(.horizontal, 18).padding(.top, 13).padding(.bottom, 8)
    }

    private var settingsButton: some View {
        Button { model.onOpenSettings?() } label: {
            Image(systemName: "gearshape").font(.system(size: 13)).foregroundStyle(t.ink2).frame(width: 22, height: 22)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help("Settings (⌘,)")
        .accessibilityLabel("Settings")
    }

    private var summary: String {
        let n = model.store.items.count
        let count = n == 1 ? "1 item" : "\(n) items"
        return model.storeStatus == .keychainUnavailable ? "\(count), not saved" : "\(count), encrypted"
    }

    private var searchField: some View {
        HStack(spacing: 8) {
            Image(systemName: "magnifyingglass").font(.system(size: t.brandHeader ? 12 : 15)).foregroundStyle(t.ink3)
            TextField("", text: $model.query, prompt: Text("Search history").font(t.brandHeader ? t.text(15).italic() : t.text(15)).foregroundStyle(t.ink3))
                .textFieldStyle(.plain)
                .font(t.text(15))
                .focused($searchFocused)
            if t.brandHeader { Kbd(model.prefs.hotKey.label) } else { settingsButton }
        }
        .padding(.vertical, t.brandHeader ? 5 : 9).padding(.horizontal, t.brandHeader ? 2 : 12)
        .overlay(alignment: .bottom) {
            if t.searchUnderline {
                Rectangle().fill(searchFocused && t.metaCaps ? t.accent : (t.metaCaps ? t.rule : t.ink)).frame(height: 1)
            }
        }
        .padding(.horizontal, t.searchUnderline ? 18 : 0).padding(.bottom, t.searchUnderline ? 6 : 0)
        .overlay(alignment: .bottom) { if !t.searchUnderline { Rectangle().fill(t.rule).frame(height: 1) } }
        .padding(.bottom, t.searchUnderline ? 0 : 4)
    }

    @ViewBuilder private var banners: some View {
        if model.access == .alwaysDeny {
            Banner(text: "macOS is blocking \(AppInfo.name) from reading what you copy, so nothing new is saved.",
                   action: "Open Paste Settings", run: Permissions.openPasteSettings)
        } else if model.access == .ask && !model.needsExplainer {
            Banner(text: "macOS asks before each read. Set \(AppInfo.name) to Allow in Paste from Other Apps so it stops asking.",
                   action: "Open Paste Settings", run: Permissions.openPasteSettings)
        }
        if model.storeStatus == .keychainUnavailable {
            Banner(text: "The Keychain key isn't available, so history stays in memory and nothing is written to disk.",
                   action: nil, run: {})
        } else if case .movedAside(let name) = model.storeStatus {
            Banner(text: "Older history couldn't be decrypted with this Mac's key. It was set aside as \(name).", action: nil, run: {})
        }
    }

    private var list: some View {
        ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(spacing: 0) {
                    ForEach(Array(model.rows.enumerated()), id: \.element.id) { index, item in
                        Row(item: item, index: index, selected: item.id == model.selection, model: model)
                            .id(item.id)
                        if item.pinned, index + 1 < model.rows.count, !model.rows[index + 1].pinned {
                            Rectangle().fill(t.divider == .none ? t.ruleSoft : t.rule).frame(height: 1)
                                .padding(.horizontal, 18).padding(.vertical, t.divider == .none ? 4 : 0)
                        }
                    }
                }
                .padding(.vertical, t.divider == .none ? 2 : 0)
            }
            .scrollIndicators(.automatic)
            .onChange(of: model.selection) { _, id in
                if let id { proxy.scrollTo(id) }
            }
        }
    }

    private var emptyState: some View {
        VStack(spacing: 8) {
            Spacer()
            if t.family == nil {
                Image(systemName: model.query.isEmpty ? "clipboard" : "magnifyingglass")
                    .font(.system(size: 28, weight: .light)).foregroundStyle(t.ink3).padding(.bottom, 4)
            }
            Text(model.query.isEmpty ? "Nothing copied yet" : "No matches")
                .font(t.family == nil ? t.text(15, .semibold) : t.text(22))
            Text(model.query.isEmpty
                 ? "Copy anything and it lands here, newest first. \(model.prefs.hotKey.label) opens this list from any app."
                 : "Nothing in your history contains “\(model.query)”.")
                .font(t.text(t.family == nil ? 12 : 14)).foregroundStyle(t.ink2).multilineTextAlignment(.center)
            Spacer()
        }
        .padding(.horizontal, 36)
        .frame(maxWidth: .infinity)
    }

    @ViewBuilder private var footer: some View {
        if !model.axTrusted {
            VStack(spacing: 0) {
                Rectangle().fill(t.ruleSoft).frame(height: 1)
                HStack(alignment: .center, spacing: 10) {
                    Text("↵ copies only. Allow Accessibility and it pastes into the app you were in.")
                        .font(t.family == nil ? t.text(11) : t.text(12).italic()).foregroundStyle(t.ink2)
                        .fixedSize(horizontal: false, vertical: true)
                    Spacer(minLength: 0)
                    Button("Allow…") { Permissions.requestAccessibility() }.buttonStyle(ThemedButtonStyle())
                }
                .padding(.horizontal, 14).padding(.vertical, 8)
            }
        } else if t.alwaysShowHints || model.showHints {
            VStack(spacing: 0) {
                Rectangle().fill(t.ruleSoft).frame(height: 1)
                HStack(spacing: 10) {
                    hint("Click", "copy"); hint("↵", "paste"); hint("⌘1–9", "pick"); hint("⌘P", "pin")
                    Spacer(minLength: 0)
                }
                .padding(.horizontal, t.brandHeader ? 18 : 14).padding(.vertical, 7)
            }
        }
    }

    private func hint(_ key: String, _ label: String) -> some View {
        HStack(spacing: 4) {
            Kbd(key)
            Text(t.metaString(label)).font(t.meta(11)).tracking(t.metaTracking).foregroundStyle(t.ink3)
        }
    }
}

private struct Row: View {
    let item: ClipItem
    let index: Int
    let selected: Bool
    @ObservedObject var model: AppModel
    @Environment(\.stashTheme) private var t

    private var copied: Bool { model.copiedID == item.id }

    var body: some View {
        VStack(spacing: 0) {
            Group {
                if t.singleLine { compact } else { stacked }
            }
            .padding(.horizontal, 18 - t.selectionInset).padding(.vertical, t.rowPadding)
            .background(RoundedRectangle(cornerRadius: t.selectionRadius).fill(selected || copied ? t.selection : Color.clear))
            .padding(.horizontal, t.selectionInset)
            RowDivider().padding(.horizontal, 18)
        }
        .contentShape(Rectangle())
        .onHover { if $0 { model.selection = item.id } }
        // Buttons inside the row (pin) take their own clicks, so they never copy.
        .onTapGesture { model.onCopy?(item) }
        .contextMenu {
            Button("Copy") { model.onCopy?(item) }
            if item.kind == .files {
                Button("Add to Shelf") { model.addToShelf(item) }
            }
            if !item.isSecret {
                Button(item.pinned ? "Unpin" : "Pin") { model.store.togglePin(item.id); model.refresh() }
            }
            Divider()
            Button("Delete") { model.store.remove(item.id); model.refresh() }
        }
        .help(tooltip)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(selected ? [.isButton, .isSelected] : .isButton)
        .accessibilityHint("Click to copy")
    }

    /// macOS: icon, one line of content, then "Safari · 3m" on the right.
    private var compact: some View {
        HStack(spacing: 8) {
            leadingIcon
            contentLine.frame(maxWidth: .infinity, alignment: .leading)
            if copied { copiedBadge } else {
                if item.pinned && !selected {
                    Image(systemName: "pin.fill").font(.system(size: 9)).foregroundStyle(t.accent)
                }
                Text(metaText).font(t.meta()).foregroundStyle(t.ink2).lineLimit(1).layoutPriority(1)
                if selected && !item.isSecret { pin }
                shortcut
            }
        }
        .frame(minHeight: 16)
    }

    /// Parchment and Editorial: content over a metadata line.
    private var stacked: some View {
        HStack(alignment: .firstTextBaseline, spacing: 10) {
            if t.numbers == .ledger {
                Text(index < 9 ? "\(index + 1)" : "")
                    .font(t.text(13).italic()).foregroundStyle(t.accent)
                    .frame(width: 12, alignment: .trailing)
            }
            VStack(alignment: .leading, spacing: 2) {
                if item.kind == .image, let image = model.images.image(for: item) {
                    Image(nsImage: image).resizable().interpolation(.medium).aspectRatio(contentMode: .fit)
                        .frame(maxWidth: 100, maxHeight: t.thumbHeight, alignment: .leading)
                        .overlay(Rectangle().stroke(t.ruleSoft, lineWidth: 1))
                } else {
                    contentLine
                }
                HStack(spacing: 5) {
                    Image(systemName: item.isSecret ? "key" : Format.symbol(item.kind)).font(.system(size: 9)).foregroundStyle(t.ink3)
                    Text(t.metaString([Format.kindLabel(item), metaText].joined(separator: " · ")))
                        .font(t.meta()).tracking(t.metaTracking).foregroundStyle(t.ink3).lineLimit(1)
                }
            }
            Spacer(minLength: 4)
            if copied { copiedBadge } else {
                if (item.pinned || selected) && !item.isSecret { pin }
                if t.numbers == .shortcut { shortcut }
            }
        }
    }

    @ViewBuilder private var shortcut: some View {
        if index < 9, selected || !t.singleLine {
            Text("⌘\(index + 1)")
                .font(t.metaCaps ? t.label(10, .semibold) : .system(size: 10))
                .foregroundStyle(t.ink3)
                .monospacedDigit()
                .opacity(selected ? 1 : 0.6)
        }
    }

    private var copiedBadge: some View {
        HStack(spacing: 3) {
            Image(systemName: "checkmark").font(.system(size: 10, weight: .bold))
            Text(t.metaString("Copied")).font(t.meta()).tracking(t.metaTracking)
        }
        .foregroundStyle(t.accent)
        .transition(.opacity)
    }

    @ViewBuilder private var leadingIcon: some View {
        let side = t.thumbHeight
        if item.isSecret {
            Image(systemName: "key.fill")
                .font(.system(size: 11))
                .foregroundStyle(selected ? t.accent : t.ink2)
                .frame(width: side, height: side)
        } else if item.kind == .image, let image = model.images.image(for: item) {
            Image(nsImage: image).resizable().interpolation(.medium).aspectRatio(contentMode: .fill)
                .frame(width: side, height: side)
                .clipShape(RoundedRectangle(cornerRadius: 3))
                .overlay(RoundedRectangle(cornerRadius: 3).stroke(t.ruleSoft, lineWidth: 0.5))
        } else if item.kind == .files, let path = item.files?.first {
            Image(nsImage: NSWorkspace.shared.icon(forFile: path)).resizable()
                .frame(width: 16, height: 16).frame(width: side, height: side)
        } else {
            Image(systemName: Format.symbol(item.kind))
                .font(.system(size: 12))
                .foregroundStyle(selected ? t.accent : t.ink2)
                .frame(width: side, height: side)
        }
    }

    @ViewBuilder private var contentLine: some View {
        let font = t.text(t.titleSize)
        if item.isSecret {
            Text(selected && model.revealing ? item.text : Format.mask)
                .font(selected && model.revealing ? font.monospaced() : font)
                .lineLimit(1).truncationMode(.middle)
                .accessibilityLabel(selected && model.revealing ? item.text : "Password, hidden")
        } else {
            plainContentLine(font)
        }
    }

    @ViewBuilder private func plainContentLine(_ font: Font) -> some View {
        switch item.kind {
        case .image:
            Text("Image").font(font)
        case .files:
            let files = item.files ?? []
            let first = files.first.map { ($0 as NSString).lastPathComponent } ?? ""
            Text(files.count > 1 ? "\(first) and \(files.count - 1) more" : first)
                .font(font).lineLimit(1).truncationMode(.middle)
        case .url:
            Text(item.text).font(font)
                .underline(t.family != nil, color: t.ruleSoft)
                .lineLimit(1).truncationMode(.middle)
        case .text, .rich:
            Text(Format.preview(item.text)).font(font).lineLimit(t.previewLines)
                .foregroundStyle(t.metaCaps && !selected ? t.ink2 : t.ink)
        }
    }

    /// "Safari · 3m"; images lead with their size, files with their count.
    private var metaText: String {
        var parts: [String] = []
        if item.isSecret {
            if let s = item.sourceName { parts.append(s) }
            parts.append(Format.secretTimeLeft(item, seconds: model.prefs.secretSeconds))
            return parts.joined(separator: " · ")
        }
        if t.singleLine {
            if let image = item.image { parts.append("\(image.width)×\(image.height)") }
            if let n = item.files?.count, n > 1 { parts.append("\(n) files") }
        }
        if let s = item.sourceName { parts.append(s) }
        parts.append(Format.age(item.lastCopied))
        return parts.joined(separator: " · ")
    }

    private var tooltip: String {
        if item.isSecret { return "Password, kept in memory only. Hold ⌥ to show it; click to copy." }
        switch item.kind {
        case .image: return item.image.map { "Image, \($0.width)×\($0.height), \(Format.bytes($0.bytes))" } ?? "Image"
        case .files: return (item.files ?? []).joined(separator: "\n")
        default: return String(item.text.prefix(600))
        }
    }

    private var pin: some View {
        Button { model.store.togglePin(item.id); model.refresh() } label: {
            Image(systemName: item.pinned ? "pin.fill" : "pin")
                .font(.system(size: 10))
                .foregroundStyle(item.pinned ? t.accent : t.ink3)
                .frame(width: 16, height: 16)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help(item.pinned ? "Unpin (⌘P)" : "Pin, so it never expires (⌘P)")
        .accessibilityLabel(item.pinned ? "Unpin" : "Pin")
    }
}

/// Files gathered across copies, acted on together.
private struct ShelfView: View {
    @ObservedObject var model: AppModel
    @Environment(\.stashTheme) private var t
    private let shown = 4

    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            HStack(spacing: 6) {
                Image(systemName: "tray.full").font(.system(size: 11)).foregroundStyle(t.ink2)
                Text(t.metaString(model.shelf.count == 1 ? "Shelf · 1 file" : "Shelf · \(model.shelf.count) files"))
                    .font(t.meta(11)).tracking(t.metaTracking).foregroundStyle(t.ink2)
                Spacer(minLength: 4)
                action("doc.on.doc", "Copy all files (paste them in Finder)") { model.onShelfCopy?() }
                action("text.quote", "Copy paths as text") { model.onShelfCopyPaths?() }
                action("folder", "Reveal in Finder") { model.revealShelf() }
                action("xmark.circle", "Clear the Shelf") { model.store.clearShelf() }
            }
            ForEach(model.shelf.prefix(shown), id: \.self) { path in
                HStack(spacing: 6) {
                    Image(nsImage: NSWorkspace.shared.icon(forFile: path)).resizable().frame(width: 14, height: 14)
                    Text((path as NSString).lastPathComponent).font(t.text(12)).lineLimit(1).truncationMode(.middle)
                    Spacer(minLength: 4)
                    Button { model.store.removeFromShelf(path) } label: {
                        Image(systemName: "xmark").font(.system(size: 9)).foregroundStyle(t.ink3).frame(width: 14, height: 14)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .help("Remove from the Shelf")
                    .accessibilityLabel("Remove \((path as NSString).lastPathComponent) from the Shelf")
                }
                .help(path)
            }
            if model.shelf.count > shown {
                Text("and \(model.shelf.count - shown) more").font(t.meta(11)).foregroundStyle(t.ink3)
            }
        }
        .padding(.horizontal, 10).padding(.vertical, 7)
        .background(RoundedRectangle(cornerRadius: t.selectionRadius == 0 ? 0 : 8).fill(t.paperHi))
        .overlay(RoundedRectangle(cornerRadius: t.selectionRadius == 0 ? 0 : 8).stroke(t.family == nil ? t.ruleSoft : t.rule, lineWidth: 1))
        .padding(.horizontal, 14).padding(.vertical, 5)
    }

    private func action(_ symbol: String, _ label: String, run: @escaping () -> Void) -> some View {
        Button(action: run) {
            Image(systemName: symbol).font(.system(size: 11)).foregroundStyle(t.ink2).frame(width: 20, height: 18)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help(label)
        .accessibilityLabel(label)
    }
}

private struct Banner: View {
    let text: String
    let action: String?
    let run: () -> Void
    @Environment(\.stashTheme) private var t
    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(text).font(t.text(t.family == nil ? 12 : 13)).foregroundStyle(t.ink2).fixedSize(horizontal: false, vertical: true)
            if let action { Button(action, action: run).buttonStyle(ThemedButtonStyle()) }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(10)
        .background(RoundedRectangle(cornerRadius: t.selectionRadius == 0 ? 0 : 8).fill(t.paperHi))
        .overlay(RoundedRectangle(cornerRadius: t.selectionRadius == 0 ? 0 : 8).stroke(t.family == nil ? t.ruleSoft : t.rule, lineWidth: 1))
        .padding(.horizontal, 14).padding(.vertical, 6)
    }
}

/// Shown once, before the first read, when macOS hasn't been asked yet.
private struct PasteboardExplainer: View {
    @ObservedObject var model: AppModel
    @Environment(\.stashTheme) private var t
    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("macOS will ask once").font(t.family == nil ? t.text(17, .semibold) : t.text(22))
            Text("To keep a history, \(AppInfo.name) reads what you copy in other apps. macOS treats that as pasting from other apps and shows a prompt the first time.")
                .font(t.text(t.family == nil ? 13 : 14)).foregroundStyle(t.ink2).fixedSize(horizontal: false, vertical: true)
            Text("Choose Allow. After that it just works, and you can change it later in System Settings › Privacy & Security › Paste from Other Apps.")
                .font(t.text(t.family == nil ? 13 : 14)).foregroundStyle(t.ink2).fixedSize(horizontal: false, vertical: true)
            Text("Copies from password managers and the apps you exclude are never read.")
                .font(t.family == nil ? t.text(12) : t.text(13).italic()).foregroundStyle(t.ink3).fixedSize(horizontal: false, vertical: true)
            Button("Start keeping history") { model.onExplained?() }.buttonStyle(ThemedButtonStyle(primary: true))
            Spacer()
        }
        .padding(.horizontal, 18).padding(.top, 14)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }
}
