# Changelog

All notable changes to Vibe Pocket are documented in this file.
The format is based on [Keep a Changelog](https://keepachangelog.com/en/1.1.0/),
and this project follows [Semantic Versioning](https://semver.org/spec/v2.0.0.html).

## [Unreleased]

### Added

- **Custom environment labels** — when a key's environment is `.custom`,
  you can now type a label like `qa`, `preview`, or `edge` and it shows up
  on the badge instead of the literal word "custom". See
  `APIKey.customEnvironmentLabel` and `EnvironmentBadge.init(key:)`.
- **"Copy Value" in sidebar context menu** — right-click any key in the
  sidebar to copy its decrypted secret straight to the clipboard (still
  honors the 60-second auto-clear). Closes the last gap in PRD §10 v1.2.

- **Multiple profiles** — top-level grouping above projects. Tab bar in
  sidebar lets you switch between independent vaults (Personal / Work /
  etc.) under a single master password. Existing data auto-migrates to a
  default "Personal" profile.
- **Provider + Account email fields** on API keys — surface the vendor
  ("Stripe", "AWS") and account that a key belongs to. Visible in the form,
  detail panel, and as a sidebar subtitle.
- **Folder-based sync (opt-in)** — pick a folder on disk (e.g. inside iCloud
  Drive, Dropbox, Google Drive). The app writes an encrypted `.vp` file there
  whenever your vault changes. Your cloud provider handles syncing it to
  other devices. **No network entitlement was added** to the app; the cloud
  client your provider ships does the network work. See PRD §3 / §11 for the
  updated security checklist.
- **Automatic backups** every 1 hour to the app sandbox container, with
  retention (last 24 hourly + last 7 daily) and a one-tap restore in
  Settings → Data → Automatic Backups.

### Fixed

- **Touch ID / Face ID now works with ad-hoc signing** — biometric unlock
  previously failed silently because `SecAccessControl(.biometryCurrentSet)`
  requires an Apple Developer-signed bundle. Replaced with
  `LAContext.evaluatePolicy` as the biometric gate + standard Keychain storage.
  Touch ID prompt now appears correctly on setup and unlock.
- **Hardened Runtime enabled** — `ENABLE_HARDENED_RUNTIME` set to `YES` in
  `project.yml`. Required for proper code signing behavior on macOS.
- Settings ⋯ menu icon was nearly invisible in light mode (replaced `Label`
  with explicit `Image` + `.foregroundStyle(.primary)`).
- `.vp` file UTI was registered only at runtime, so the file picker rejected
  files Vibe Pocket itself produced. `UTExportedTypeDeclarations` now
  declared in `Info.plist` so `.vp` resolves to `com.vibepocket.vp`.
- Re-importing a `.vp` that contained the same UUIDs silently did nothing.
  Import now reports inserted vs skipped counts and points users at Restore
  for full replace.

## [1.0.0] — 2026-05-13

First public release. macOS-first MVP.

### Added

- AES-256-GCM encryption with PBKDF2-SHA256 key derivation (100k iterations)
- Layered authentication: master password → 6-digit PIN → Face ID / Touch ID
- Tree-style sidebar: Project → API Keys with SF Symbol + color
- Environment labels (dev / staging / prod / custom) with colored badges
- Expiry tracking with warning (< 30 days) and danger (< 7 days) badges
- Masked value display with reveal toggle (auto-hides after 30s)
- Clipboard auto-clear 60 seconds after copy
- Encrypted `.vp` file export and import (sharable via AirDrop / email)
- Light / Dark / System appearance mode
- Auto-lock on app background, configurable timer (1 / 5 / 15 / 30 min / never)
- Drag-and-drop reordering for projects and keys
- Duplicate project / duplicate key actions
- macOS keyboard shortcuts: ⌘N (new project), ⇧⌘N (new key), ⌘E (edit),
  ⌘D (duplicate), ⌥⌘C (copy value), ⌘⌫ (delete), ⌘⇧L (lock now), ⌘, (settings)
- Lockout after 3 wrong master password / 5 wrong PIN attempts (30 min cooldown)
- App Sandbox enabled, no network entitlements (fully offline)
- Unit tests for Encryption, Export, Auth, Keychain, and Clipboard services

<!--
Once you publish, replace `<your-username>` below with your GitHub handle
(or org) so these reference links resolve.
-->

[Unreleased]: https://github.com/adryndian/vibe-pocket/compare/v1.0.0...HEAD
[1.0.0]: https://github.com/adryndian/vibe-pocket/releases/tag/v1.0.0
