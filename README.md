<div align="center">

# Vibe Pocket

**A local-first, open-source API key & token vault for macOS.**

Pocket-sized, fully offline, end-to-end encrypted. Built for developers who
keep dozens of secrets across `.env` files, Notion pages, sticky notes, and
chat history — and want one boring, native, Apple-shaped place to put them.

[![License: MIT](https://img.shields.io/badge/license-MIT-blue.svg)](LICENSE)
[![Swift 6](https://img.shields.io/badge/swift-6.0-orange.svg)](https://swift.org)
[![macOS 14+](https://img.shields.io/badge/macOS-14%2B-lightgrey.svg)](#)
[![Build & Test](https://img.shields.io/badge/CI-GitHub%20Actions-blue.svg)](.github/workflows/build.yml)
[![No Network](https://img.shields.io/badge/network-zero-success.svg)](#security-model)

<img src="docs/screenshot.png" alt="Vibe Pocket — API Key Vault" width="800">

</div>

---

## Why?

Solutions like 1Password and Bitwarden are general-purpose and cloud-based —
your secrets travel through someone else's infrastructure. Tools like
`.env` files, Notion docs, and chat history are convenient but unencrypted
and scattered.

**Vibe Pocket** is the smallest possible thing that solves this problem
correctly:

- � **AES-256-GCM** encryption with per-entry nonce, **PBKDF2-SHA256
  (100k iterations)** key derivation
- 🚫 **Zero network entitlement.** The App Sandbox literally cannot make
  outbound connections — verified at build time in CI
- � **Layered unlock**: Master Password → 6-digit PIN → Touch ID / Face ID
- 🗂 **Profiles → Projects → Keys** — group secrets by client, environment,
  or anything you like
- 📋 **Auto-clear clipboard** 60s after copy, **auto-hide reveal** 30s after
  toggle, **auto-lock** on background
- ⏰ **Expiry tracking** with warning + danger badges
- � **Hourly automatic backups** + **opt-in folder sync** (write to your
  iCloud Drive / Dropbox / Google Drive folder; their client handles the
  network — Vibe Pocket never does)
- 📤 **Encrypted `.vp` export** sharable via AirDrop / email
- 🌗 Light / Dark / System theme

> ⚠️ **Stability:** v1.x is daily-use ready for personal dev secrets. It
> has not yet been hardened for use as the **sole** copy of business-critical
> credentials. See [`SECURITY.md`](SECURITY.md) for the threat model and
> [Stability](#stability) below.

---

## Tech stack

| Layer | Tech |
|---|---|
| Language | Swift 6 (strict concurrency) |
| UI | SwiftUI (no UIKit / AppKit in shared code) |
| Persistence | SwiftData (`@Model`) |
| Crypto | CryptoKit + CommonCrypto |
| Auth | LocalAuthentication + Security (Keychain) |
| Project gen | XcodeGen |
| IDE | Xcode 16+ (developed against 26.x) |

**Zero third-party dependencies.** Apple frameworks only.

---

## Install

### Option 1 — Download the DMG (recommended for users)

1. Grab the latest `VibePocket-X.Y.Z.dmg` from the
   [Releases page](https://github.com/adryndian/vibe-pocket/releases).
2. Verify the SHA-256 against the published `.dmg.sha256` file:

   ```bash
   shasum -a 256 -c VibePocket-X.Y.Z.dmg.sha256
   ```

3. Open the DMG and drag **VibePocket** onto **Applications**.
4. The first time you launch it, macOS will refuse because the app is
   ad-hoc signed (no Apple Developer ID). Bypass once:

   ```bash
   xattr -dr com.apple.quarantine /Applications/VibePocket.app
   open /Applications/VibePocket.app
   ```

   Or right-click → **Open** → confirm the "developer cannot be verified"
   warning. From then on it just opens normally.

> **Why no notarization?** Apple notarization requires a paid Developer
> account. Vibe Pocket is built ad-hoc so anyone can build & ship without
> $99/yr. If you'd rather not run an unsigned build, [build from source](#option-2--build-from-source-recommended-for-developers).

### Option 2 — Build from source (recommended for developers)

You need:

- macOS 14 (Sonoma) or newer
- Xcode 16+
- [`xcodegen`](https://github.com/yonaskolb/XcodeGen): `brew install xcodegen`

Then:

```bash
git clone https://github.com/adryndian/vibe-pocket.git
cd vibe-pocket
./scripts/install.sh
```

This script:

1. Regenerates `VibePocket.xcodeproj` from `project.yml`
2. Renders the app icon from the source `.icon` file
3. Runs the unit tests
4. Builds Release configuration with **ad-hoc ("Sign to Run Locally")** code
   signing — no Apple Developer account needed
5. Installs to `/Applications/VibePocket.app`
6. Cleans up stale build artifacts so Finder only shows one Vibe Pocket

### Option 3 — Build a DMG yourself

Want to ship a build to a friend? Or test the install experience end-to-end?

```bash
./scripts/build-dmg.sh             # auto-detects version from project.yml
./scripts/build-dmg.sh 1.0.1       # or pass an explicit version
```

Outputs `dist/VibePocket-<version>.dmg` plus a SHA-256 checksum next to it.

User data ends up in:

- `~/Library/Containers/com.vibepocket.app/Data/` — SwiftData store + auto-backups
- macOS Keychain — service `com.vibepocket.app.vault`

To uninstall everything:

```bash
rm -rf /Applications/VibePocket.app ~/Library/Containers/com.vibepocket.app
security delete-generic-password -s com.vibepocket.app.vault || true
```

### Two Vibe Pockets in Finder?

Every `xcodebuild build` produces a `.app` and macOS auto-registers it with
LaunchServices, so dev iterations can leave duplicates around:

```bash
./scripts/cleanup-finder.sh
```

Unregisters all stale build copies and refreshes Finder. Only the
`/Applications` install survives.

---

## Develop

```bash
brew install xcodegen
xcodegen generate
open VibePocket.xcodeproj
```

CLI build & unit tests:

```bash
xcodebuild -project VibePocket.xcodeproj \
  -scheme VibePocket \
  -destination 'platform=macOS' \
  -configuration Debug \
  test
```

### Project layout

```
VibePocket/
├── VibePocketApp.swift           # @main, scene + ModelContainer
├── ContentView.swift             # Root NavigationSplitView + lifecycle
├── Models/                       # SwiftData @Model: Profile, Project, APIKey
├── Views/
│   ├── Auth/                     # Onboarding + unlock screens
│   ├── Main/                     # Sidebar, Detail, ProfileTabs, EmptyState
│   ├── Profile/                  # Profile form
│   ├── Project/                  # Project form
│   ├── Key/                      # Key form, ExpandableSection
│   ├── Settings/                 # Security / Appearance / Backup / Sync / Data
│   └── Components/               # MaskedValueField, EnvironmentBadge, etc.
├── Services/                     # Encryption, Auth, Backup, Sync, Profile, Export
├── Utilities/                    # Keychain, color, date, view modifiers
└── Resources/                    # Assets.xcassets, AppIcon.icon, Info.plist, entitlements
```

### Documentation

- [`vibe-pocket-prd.md`](vibe-pocket-prd.md) — full PRD, architecture, roadmap
- [`CLAUDE.md`](CLAUDE.md) — context for AI coding agents (Claude / Cursor / Devin)
- [`rules.md`](rules.md) — coding rules, security rules, code style
- [`SECURITY.md`](SECURITY.md) — threat model + responsible disclosure
- [`CONTRIBUTING.md`](CONTRIBUTING.md) — PR checklist + ground rules
- [`CHANGELOG.md`](CHANGELOG.md) — version history

---

## Security model

The full threat model lives in [`SECURITY.md`](SECURITY.md). Summary:

| Threat | Defense |
|---|---|
| Casual access to an unlocked Mac | Auto-lock on background, configurable timer, ⌘⇧L |
| Stolen device with disk image | AES-256-GCM encryption at rest, master password never stored |
| Cloud / network exfiltration | App Sandbox with **no network entitlement** — verified by CI |
| Brute force PIN / password | PBKDF2-SHA256 100k iters, lockout after 3 wrong password / 5 wrong PIN |
| Tampering with encrypted blobs | AES-GCM authentication tag detects any bit flip |
| Clipboard scraping | Auto-clear clipboard 60s after copy |
| Shoulder-surfing | Value masked by default, reveal auto-hides in 30s |
| iCloud / backup snooping | Keychain `WhenUnlockedThisDeviceOnly` — never syncs |

### Sync caveat (opt-in)

Folder sync is **opt-in** and uses a security-scoped bookmark to a folder
**you** pick. Vibe Pocket writes the same encrypted `.vp` blob there; your
cloud provider's app handles uploading. The app itself never makes a network
request — see PRD §3 / §11.

A cloud provider can still see file size & modification times. Content
remains encrypted with your master password.

---

## Stability

v1.x is **stable for personal daily use**. Not yet recommended for:

- ❌ Sole storage of business-critical secrets without offsite backup
- ❌ Multi-user collaboration (single-user only)
- ❌ App Store distribution (needs Developer ID + notarization)

**Always export `.vp` to external storage regularly during the first few
weeks of use.** It's encrypted, safe to put on iCloud / a USB stick /
elsewhere.

Tested coverage:

```
46 unit tests in 8 suites, all passing:
  AuthService, BackupService, ClipboardService, EncryptionService,
  ExportService, KeychainHelper, ProfileService, SyncService
```

UI tests are smoke-only — they require code signing to run reliably.

---

## Roadmap

See [PRD §10](vibe-pocket-prd.md#10-feature-roadmap) for the canonical list.

- **v1.0** ✅ macOS MVP — auth, CRUD, encryption, export/import, auto-lock
- **v1.x** ✅ Profiles, provider/email metadata, hourly backups, folder sync
- **v1.2** Search global, expiry notifications, drag-reorder polish
- **v1.3** Tags, favorites, recently used, multiple vaults
- **v2.0** iOS via Mac Catalyst, then Windows / Android in a separate repo

---

## Contributing

PRs welcome — please read [`CONTRIBUTING.md`](CONTRIBUTING.md) and
[`rules.md`](rules.md) first. The bar for changes touching crypto, auth,
or sandbox entitlements is intentionally high: include tests + a brief
threat-model note in your PR description.

Found a security issue? **Don't open a public issue.** See
[`SECURITY.md`](SECURITY.md) for responsible disclosure.

---

## License

[MIT](LICENSE).

Vibe Pocket is built with ❤️ and a healthy paranoia about secrets.
