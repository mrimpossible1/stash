<p align="center">
  <img src="app/AppIcon-1024.png" width="108" height="108" alt="Stash app icon" />
</p>

<h1 align="center">Stash</h1>

<p align="center">
  <strong>Local-first, AES-GCM encrypted clipboard history &amp; file Shelf for the macOS menu bar.</strong><br/>
  Native Swift &amp; SwiftUI · Zero Electron · Zero Cloud · Zero Subscription · macOS 15.4+
</p>

<p align="center">
  <em>Shipped for <a href="https://12daysofshipmas.com/day/08/">Day 08 of the 12 Days of Shipmas</a> by <a href="https://x.com/joelrunyon">@joelrunyon</a> · Sponsored by <a href="https://impossible.co/?ref=12daysofshipmas">IMPOSSIBLE®</a></em>
</p>

<p align="center">
  <img src="docs/screenshots/stash-editorial.png" width="260" alt="Stash Editorial dark look" />
  &nbsp;
  <img src="docs/screenshots/stash-parchment.png" width="260" alt="Stash Parchment look" />
  &nbsp;
  <img src="docs/screenshots/stash-macos-dark.png" width="260" alt="Stash native macOS Dark look" />
</p>

---

## Why Stash?

Most Mac clipboard managers turned into heavy Electron apps, cloud-sync subscriptions, or black boxes sitting on top of everything you copy all day — passwords, API keys, links, notes, and files.

**Stash** is a small, fast, auditable Swift menu bar app that treats your clipboard history like sensitive data by default.

## Features

- **AES-GCM encrypted at rest** — Generates a 256-bit random master key in your local macOS login Keychain (`WhenUnlockedThisDeviceOnly`, never synced to iCloud). The history index and every image blob are sealed with `CryptoKit` AES-GCM under HKDF-derived per-purpose keys bound as associated data. Stored inside a `0700` directory excluded from Time Machine, with **zero plaintext fallback**.
- **Safe around password managers** — Password managers (1Password, Bitwarden, Keychain, etc.) are excluded by default. Optionally enable **Remember password-manager copies briefly** to keep concealed copies masked in **RAM only for 90 seconds** (never written to disk).
- **The Shelf** — Stage files you're moving between apps or folders (or turn on Auto-Shelf for copied files), then batch-copy the files or their paths in a single click.
- **Keyboard-first workflow** — Toggle from anywhere with `⇧⌘V`, search across text, URLs, rich text, images, and files, click to copy, press `↩` to paste, `⌘1–9` to quick-pick, and `⌘P` to pin favorites.
- **3 built-in looks** — Switch between **macOS System** (Light & Dark), **Parchment**, and **Editorial**.
- **Custom app exclusions & retention limits** — Exclude any app bundle ID, cap item counts, image bytes, and retention days.

## Requirements

- **macOS 15.4 or later** (uses macOS 15.4's `NSPasteboard.accessBehavior` API)
- **Xcode Command Line Tools** (or Xcode) to build locally

## Build & Install (15 seconds)

```bash
git clone https://github.com/mrimpossible1/stash.git
cd stash
./build-app.sh
cp -R dist/Stash.app /Applications/
open /Applications/Stash.app
```

`./build-app.sh` compiles the release Swift binary, runs `stash-selftest`, signs the app with hardened runtime (using your local Apple Development certificate if installed, or ad-hoc signing otherwise — pass `SIGN_ID=-` to force ad-hoc), and outputs `dist/Stash.app`.

> **Tip on Keychain prompts:** Signing with a stable local certificate (`Apple Development`) keeps your macOS Accessibility / Pasteboard permissions and login Keychain ACL intact across rebuilds.

### Permissions

- **Pasteboard access:** Grant *Always Allow* in macOS System Settings when prompted so Stash can capture copies cleanly without repeated system banners.
- **Accessibility (optional):** Needed only if you want `↩` in Stash to paste directly into the previous app (click-to-copy works without Accessibility).

## Keyboard Shortcuts

| Shortcut | Action |
| :--- | :--- |
| `⇧⌘V` | Toggle Stash popover (customizable in Settings) |
| `Click` | Copy item to clipboard |
| `↩` | Paste directly into the active app |
| `⌘1–9` | Quick-pick top 9 items |
| `⌘P` | Pin / unpin selected item |

## Render Screenshots & Run Self-Tests

```bash
# Run built-in encryption, storage & monitor self-tests
./build-app.sh

# Render demo screenshots in all looks without touching your real clipboard history
dist/Stash.app/Contents/MacOS/Stash --snapshot /tmp/stash-snapshots
```

## License

[MIT](LICENSE) — built by [Joel Runyon](https://joelrunyon.com/) for [12 Days of Shipmas](https://12daysofshipmas.com/day/08/).
