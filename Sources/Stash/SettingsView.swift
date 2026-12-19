import AppKit
import StashCore
import SwiftUI

struct SettingsView: View {
    @ObservedObject var model: AppModel
    var onClear: () -> Void
    var onForget: () -> Void
    var height: CGFloat = 680

    var body: some View {
        SettingsForm(model: model, onClear: onClear, onForget: onForget, height: height).stashTheme(model.theme)
    }
}

private struct SettingsForm: View {
    @ObservedObject var model: AppModel
    @Environment(\.stashTheme) private var t
    var onClear: () -> Void
    var onForget: () -> Void
    var height: CGFloat
    @State private var recording = false
    @State private var monitor: Any?
    @State private var newID = ""
    @State private var loginError: String?

    var body: some View {
        Form {
            Section {
                Picker("Theme", selection: $model.prefs.theme) {
                    ForEach(StashTheme.all) { Text($0.label).tag($0.id) }
                }
            } header: {
                heading("Appearance")
            } footer: {
                note("macOS follows light and dark mode. Parchment and Editorial come from Disk Atlas; Parchment is always light, Editorial always dark.")
            }

            Section {
                limitRow("Keep up to", value: $model.prefs.maxItems, unit: "items", defaultValue: 500, step: 50)
                limitRow("Keep for", value: $model.prefs.maxDays, unit: "days", defaultValue: 30, step: 1)
                limitRow("Images up to", value: $model.prefs.imageCapMB, unit: "MB in total", defaultValue: 500, step: 50)
            } header: {
                heading("History")
            } footer: {
                note("Whichever limit is reached first wins. Pinned items never expire. Over the image limit, the oldest unpinned images go first.")
            }

            Section {
                Toggle("Remember password-manager copies briefly", isOn: $model.prefs.rememberSecrets)
                if model.prefs.rememberSecrets {
                    Picker("Forget them after", selection: $model.prefs.secretSeconds) {
                        Text("30 seconds").tag(30)
                        Text("90 seconds").tag(90)
                        Text("5 minutes").tag(300)
                    }
                }
            } header: {
                heading("Passwords")
            } footer: {
                note("When on, copies that password managers mark as concealed are kept in memory only, never written to disk. They show as dots (hold ⌥ to see one), can't be pinned, don't show up in search, and are forgotten when the time runs out, the Mac sleeps or locks, or \(AppInfo.name) quits.")
            }

            Section {
                Toggle("Add copied files to the Shelf automatically", isOn: $model.prefs.autoShelf)
            } header: {
                heading("Shelf")
            } footer: {
                note("The Shelf collects files from several copies so you can paste, copy or reveal them together. Add a file row with ⌘B or by right-clicking it.")
            }

            Section {
                LabeledContent("Open \(AppInfo.name)") {
                    HStack(spacing: 8) {
                        Button(recording ? "Press a shortcut…" : model.prefs.hotKey.label) { recording ? stopRecording() : startRecording() }
                            .frame(minWidth: 120)
                        if model.prefs.hotKey != .standard {
                            Button("Reset") { model.prefs.hotKey = .standard }
                        }
                    }
                }
                if let problem = model.hotKeyProblem {
                    Text(problem).font(.callout).foregroundStyle(t.accent)
                }
                Toggle("Launch at login", isOn: Binding(
                    get: { model.loginItem.on || model.loginItem.needsApproval },
                    set: { on in loginError = LoginItem.set(on); model.loginItem = LoginItem.state }))
                if model.loginItem.needsApproval { note("Allow \(AppInfo.name) in System Settings › General › Login Items.") }
                if let loginError { Text(loginError).font(.callout).foregroundStyle(t.accent) }
            } header: {
                heading("Shortcut and startup")
            }

            Section {
                ForEach(model.prefs.excludedApps, id: \.self) { id in
                    HStack {
                        AppLabel(bundleID: id)
                        Spacer()
                        Button { model.prefs.excludedApps.removeAll { $0 == id } } label: { Image(systemName: "minus.circle") }
                            .buttonStyle(.borderless)
                            .help("Stop ignoring this app")
                            .accessibilityLabel("Remove \(id)")
                    }
                }
                HStack {
                    TextField("Bundle ID, e.g. com.example.app", text: $newID)
                        .onSubmit(addTyped)
                    Button("Add", action: addTyped).disabled(newID.trimmingCharacters(in: .whitespaces).isEmpty)
                    Button("Choose App…", action: chooseApp)
                }
            } header: {
                heading("Ignore copies from")
            } footer: {
                note(model.prefs.rememberSecrets
                     ? "Copies made in these apps are never read, except password-manager copies while Remember password-manager copies is on (memory only). Apps you add yourself stay fully ignored."
                     : "Copies made in these apps are never read. Items that password managers mark as concealed or transient are skipped from every app.")
            }

            Section {
                permissionRow("Paste from other apps", ok: model.access == .alwaysAllow,
                              detail: model.access == .alwaysAllow ? "Allowed" : model.access == .alwaysDeny ? "Blocked" : "macOS asks",
                              action: Permissions.openPasteSettings)
                permissionRow("Accessibility", ok: model.axTrusted,
                              detail: model.axTrusted ? "Allowed: ↵ pastes into the app you were in" : "Not allowed: ↵ only copies",
                              action: Permissions.requestAccessibility)
            } header: {
                heading("Permissions")
            }

            Section {
                HStack {
                    Button("Clear History…", action: onClear)
                    Spacer()
                    Button("Forget Everything…", role: .destructive, action: onForget)
                }
            } header: {
                heading("Data")
            } footer: {
                note("History is sealed with AES-GCM in ~/Library/Application Support/\(AppInfo.name), excluded from Time Machine. The key lives in your login keychain as “\(AppInfo.keychainService)”. Clear History keeps pinned items; Forget Everything deletes all history and the key.")
            }

            Section {
                HStack {
                    Spacer()
                    Button("Quit \(AppInfo.name)") { NSApp.terminate(nil) }
                }
            }
        }
        .formStyle(.grouped)
        .scrollContentBackground(t.paper == nil ? .automatic : .hidden)
        .background(t.paper ?? Color.clear)
        .tint(t.accent)
        .frame(width: 520, height: height)
        .onDisappear(perform: stopRecording)
    }

    @ViewBuilder private func heading(_ s: String) -> some View {
        if t.family == nil { Text(s) } else { Text(s).font(t.text(15, .semibold)).foregroundStyle(t.ink) }
    }

    @ViewBuilder private func note(_ s: String) -> some View {
        if t.family == nil { Text(s).font(.callout).foregroundStyle(.secondary) }
        else { Text(s).font(t.text(12).italic()).foregroundStyle(t.ink3) }
    }

    private func limitRow(_ label: String, value: Binding<Int>, unit: String, defaultValue: Int, step: Int) -> some View {
        HStack {
            Toggle(label, isOn: Binding(get: { value.wrappedValue > 0 }, set: { value.wrappedValue = $0 ? defaultValue : 0 }))
            Spacer()
            if value.wrappedValue > 0 {
                TextField("", value: value, format: .number).frame(width: 64).multilineTextAlignment(.trailing).labelsHidden()
                Stepper("", value: value, in: 1...100_000, step: step).labelsHidden()
                Text(unit).foregroundStyle(t.ink2)
            } else {
                Text("No limit").foregroundStyle(t.ink3)
            }
        }
    }

    private func permissionRow(_ title: String, ok: Bool, detail: String, action: @escaping () -> Void) -> some View {
        HStack {
            Image(systemName: ok ? "checkmark.circle.fill" : "exclamationmark.circle").foregroundStyle(ok ? t.live : t.accent)
            VStack(alignment: .leading, spacing: 1) {
                Text(title)
                Text(detail).font(.callout).foregroundStyle(t.ink3)
            }
            Spacer()
            if !ok { Button("Open Settings…", action: action) }
        }
    }

    private func addTyped() {
        let id = newID.trimmingCharacters(in: .whitespaces)
        guard !id.isEmpty, !model.prefs.excludedApps.contains(id) else { return }
        model.prefs.excludedApps.append(id)
        newID = ""
    }

    private func chooseApp() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.application]
        panel.directoryURL = URL(fileURLWithPath: "/Applications")
        guard panel.runModal() == .OK, let url = panel.url, let id = Bundle(url: url)?.bundleIdentifier,
              !model.prefs.excludedApps.contains(id) else { return }
        model.prefs.excludedApps.append(id)
    }

    private func startRecording() {
        recording = true
        monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { event in
            if event.keyCode == 53 { stopRecording(); return nil } // Esc cancels
            let mods = HotKey.carbonModifiers(event.modifierFlags)
            guard mods != 0 else { NSSound.beep(); return nil }
            model.prefs.hotKey = HotKeySpec(keyCode: UInt32(event.keyCode), modifiers: mods, label: HotKey.label(event))
            stopRecording()
            return nil
        }
    }

    private func stopRecording() {
        recording = false
        if let monitor { NSEvent.removeMonitor(monitor) }
        monitor = nil
    }
}

private struct AppLabel: View {
    let bundleID: String
    @Environment(\.stashTheme) private var t
    static let knownNames = [
        "com.1password.1password": "1Password", "com.agilebits.onepassword7": "1Password 7",
        "com.agilebits.onepassword-osx": "1Password 6", "com.lastpass.LastPass": "LastPass",
        "com.dashlane.dashlanephonefinal": "Dashlane", "org.keepassxc.keepassxc": "KeePassXC",
        "com.keepassium.mac": "KeePassium", "com.markmcguill.strongbox.mac": "Strongbox",
        "com.keepersecurity.passwordmanager": "Keeper", "in.sinew.Enpass-Desktop": "Enpass",
        "me.proton.pass.electron": "Proton Pass",
    ]
    var body: some View {
        let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID)
        HStack(spacing: 8) {
            if let url {
                Image(nsImage: NSWorkspace.shared.icon(forFile: url.path)).resizable().frame(width: 18, height: 18)
            } else {
                Image(systemName: "app.dashed").frame(width: 18, height: 18).foregroundStyle(t.ink3)
            }
            VStack(alignment: .leading, spacing: 0) {
                Text(url.map { FileManager.default.displayName(atPath: $0.path).replacingOccurrences(of: ".app", with: "") }
                     ?? Self.knownNames[bundleID] ?? bundleID)
                    .foregroundStyle(url == nil ? t.ink2 : t.ink)
                Text(url == nil ? "\(bundleID), not installed" : bundleID).font(.caption).foregroundStyle(t.ink3)
            }
        }
    }
}
