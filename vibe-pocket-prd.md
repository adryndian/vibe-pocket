# Vibe Pocket — Product Requirements Document & Master Plan

**Version:** 1.0.0  
**Date:** May 13, 2026  
**Platform:** Apple Ecosystem (macOS first, iOS via Mac Catalyst)  
**Status:** v1.x Released — Active Development

---

## 1. Executive Summary

Vibe Pocket is a **local-first**, **open source**, **security-focused** API key and token management app for developers. Data lives entirely on the user's device with no internet connection, is encrypted with AES-256-GCM, and is protected by a Master Password, Face ID / Touch ID, and a PIN fallback. The app targets developers who need a safe, organized, easy-to-use secrets store inside the Apple ecosystem.

---

## 2. Problem Statement

Modern developers juggle dozens to hundreds of API keys, tokens, and secrets from many services (Stripe, AWS, Firebase, GitHub, OpenAI, etc.). The recurring pain points are:

- API keys scattered across `.env` files, Notion, sticky notes, and chat history
- No clear categorization per project or environment
- No warning when an API key is approaching its expiry date
- Solutions like 1Password / Bitwarden are too general-purpose and expensive
- Cloud-based tools are risky — secrets shouldn't leave the device

Vibe Pocket fills the gap as a **dedicated developer tool** that is lightweight, native, and 100% offline.

---

## 3. Goals & Non-Goals

### Goals
- Provide secure, local-first API key storage
- Intuitive tree-shaped UI (Project → Keys)
- AES-256-GCM encryption for all sensitive data
- Layered authentication: Face ID / Touch ID → PIN → Master Password
- Export / Import via an encrypted `.vp` file
- Native Apple experience on macOS and iOS
- Open source under the MIT license

### Non-Goals (v1.0)
- No **server backend** or cloud database (CloudKit, Firebase, etc.)
- No team collaboration or real-time sharing
- No browser extension
- No Windows / Android version (planned in a separate repo)
- No built-in password generator

### Sync (post-v1.0, OPT-IN)
- ✅ **User-controlled folder sync** (added in v1.x): the user picks a folder
  on disk (e.g. `~/iCloud Drive/...`, `~/Dropbox/...`) where the app writes
  an encrypted `.vp` file. The user's cloud client handles syncing; the app
  itself **never uses a network entitlement**. The `.vp` file in that folder
  is one encrypted blob, openable only with the master password.
- ❌ STILL OUT: server backend, real-time sync, any in-app network access.

---

## 4. Target Users

**Primary:** Individual developers who actively code on a Mac and/or iPhone/iPad.

**Secondary:** Small teams that share secrets via encrypted `.vp` files over AirDrop or email.

**User Persona:**
- Title: Full-Stack Developer / Indie Hacker
- Platform: macOS 14+ (Sonoma), iOS 17+
- Need: Store 50–200+ API keys spread across many projects
- Pain points: Losing keys, picking the wrong environment, missing token expiries

---

## 5. Tech Stack

| Layer | Choice | Why |
|---|---|---|
| Language | Swift 6 | Modern, type-safe, first-class Apple support |
| UI Framework | SwiftUI | Declarative, Mac Catalyst support, single codebase |
| Data Persistence | SwiftData | Apple's native ORM, replaces Core Data, iOS 17+ |
| Encryption | CryptoKit (AES-256-GCM) | Built-in Apple framework, hardware-accelerated |
| Keychain | Security framework | Stores master password hash & biometric key |
| Biometric Auth | LocalAuthentication | Face ID, Touch ID via `LAContext.evaluatePolicy` |
| Export Format | JSONEncoder + CryptoKit | Encrypted `.vp` file (encrypted JSON) |
| Min Target | macOS 14 / iOS 17 | SwiftData & latest SwiftUI APIs |
| IDE | Xcode 16+ | Required for Swift 6 & SwiftData |
| CI/CD | GitHub Actions + Fastlane | Automated build, test, archive |
| License | MIT | Open-source-friendly |

---

## 6. Data Architecture

### 6.1 Data Models

```swift
// Model: Project
@Model
class Project {
    var id: UUID
    var name: String
    var sfSymbol: String        // e.g. "folder.fill", "globe", "server.rack"
    var colorHex: String        // e.g. "#FF6B6B"
    var sortOrder: Int
    var createdAt: Date
    var updatedAt: Date
    @Relationship(deleteRule: .cascade)
    var keys: [APIKey]
}

// Model: APIKey
@Model
class APIKey {
    var id: UUID
    var name: String            // Always visible
    var encryptedValue: Data    // AES-256-GCM encrypted
    var environment: Environment // .dev / .staging / .prod / .custom
    var customEnvironmentLabel: String? // Shown on badge when environment == .custom
    var description: String?    // Expandable
    var expiresAt: Date?        // Expandable, triggers warning badge
    var serviceURL: String?     // Expandable
    var provider: String?       // Vendor name (e.g. "Stripe", "AWS")
    var accountEmail: String?   // Account that owns this key
    var sortOrder: Int
    var createdAt: Date
    var updatedAt: Date
    var project: Project?
}

// Enum: Environment
enum Environment: String, Codable {
    case dev        = "Development"
    case staging    = "Staging"
    case prod       = "Production"
    case custom     = "Custom"
}
```

### 6.2 Encryption Architecture

```
Master Password (user input)
        │
        ▼
PBKDF2 (100,000 iterations, SHA-256)
        │
        ▼
Derived Key (256-bit)
        │
        ├──► Hash stored in Keychain (for verification)
        │
        └──► AES-256-GCM Key (used to encrypt/decrypt APIKey.value)
                │
                ▼
        Encrypted Data (stored in SwiftData)
        ├── ciphertext: Data
        ├── nonce: Data (12 bytes, random per entry)
        └── tag: Data (16 bytes, authentication tag)
```

### 6.3 Export File Format (`.vp`)

```json
{
  "version": "1.0",
  "app": "Vibe Pocket",
  "exported_at": "2026-05-13T00:00:00Z",
  "encrypted": true,
  "algorithm": "AES-256-GCM",
  "kdf": "PBKDF2-SHA256",
  "kdf_iterations": 100000,
  "salt": "BASE64_ENCODED_SALT",
  "projects": [
    {
      "id": "uuid-string",
      "name": "Project Alpha",
      "sfSymbol": "star.fill",
      "colorHex": "#FF6B6B",
      "sortOrder": 0,
      "createdAt": "2026-05-13T00:00:00Z",
      "keys": [
        {
          "id": "uuid-string",
          "name": "Stripe Secret Key",
          "encryptedValue": "BASE64_CIPHERTEXT",
          "nonce": "BASE64_NONCE",
          "tag": "BASE64_TAG",
          "environment": "prod",
          "customEnvironmentLabel": null,
          "description": "Payment processing",
          "expiresAt": null,
          "serviceURL": "https://stripe.com",
          "provider": "Stripe",
          "accountEmail": "dev@example.com",
          "sortOrder": 0,
          "createdAt": "2026-05-13T00:00:00Z"
        }
      ]
    }
  ]
}
```

---

## 7. Authentication & Security

### 7.1 Auth Flow

```
┌─────────────────────────────────────────────────┐
│                  FIRST LAUNCH                   │
│                                                 │
│  1. Setup Master Password (min 8 char)          │
│  2. Confirm Master Password                     │
│  3. Set 6-digit PIN (fallback)                  │
│  4. Enable Face ID / Touch ID? (optional)       │
│  5. → Home Screen                               │
└─────────────────────────────────────────────────┘

┌─────────────────────────────────────────────────┐
│               SUBSEQUENT LAUNCHES               │
│                                                 │
│  Biometric available?                           │
│  ├── YES → Face ID / Touch ID prompt            │
│  │         ├── Success → Home                  │
│  │         └── Fail (3x) → PIN entry           │
│  └── NO  → PIN entry                           │
│            ├── Success → Home                  │
│            └── Fail (5x) → Master Password     │
│                           ├── Success → Home   │
│                           └── Fail (3x) → Lock │
│                                      (30 min)  │
└─────────────────────────────────────────────────┘
```

### 7.2 Auto-Lock Settings
- 1 minute (recommended)
- 5 minutes
- 15 minutes
- 30 minutes
- When the app is backgrounded (immediate)
- Never (not advised, but available)

### 7.3 Security Rules
- Master password is **never stored** — only its PBKDF2 hash sits in Keychain
- Decrypted values are **never written to disk** — they live in memory only while displayed
- The value is cleared from memory 30 seconds after reveal or when the app locks
- Clipboard is cleared automatically 60 seconds after a copy
- Screenshots are disabled on the auth screen (iOS)

---

## 8. UI/UX Design Specification

### 8.1 Design System

| Elemen | Spec |
|---|---|
| Framework | SwiftUI native components |
| Color Mode | Light & Dark (follows system, can be overridden manually) |
| Typography | SF Pro (system font Apple) |
| Icons | SF Symbols 5 |
| Accent Color | Custom per project (user-defined) |
| App Accent | Blue (#007AFF) default Apple |
| Corner Radius | 8pt (card), 12pt (panel), 6pt (badge) |
| Spacing | 8pt grid system |

### 8.2 Screen Inventory

#### Screen 1: Auth Screen
```
┌────────────────────────────┐
│                            │
│      [App Icon]            │
│      Vibe Pocket           │
│                            │
│  ●  ●  ●  ●  ●  ●         │ ← 6-digit PIN dots
│                            │
│  [1][2][3]                 │
│  [4][5][6]                 │
│  [7][8][9]                 │
│     [0]  [⌫]               │
│                            │
│  [Use Face ID instead]     │
│  [Use Password instead]    │
└────────────────────────────┘
```

#### Screen 2: Main Screen — macOS (NavigationSplitView)
```
┌──────────────┬─────────────────────────────────────────┐
│   SIDEBAR    │              DETAIL PANEL               │
│              │                                         │
│  🔍 Search   │  Project Alpha  >  Stripe Secret Key    │
│              │  ─────────────────────────────────────  │
│  ▼ 📁 Alpha  │                                         │
│    🔑 Stripe │  Name                                   │
│    🔑 AWS    │  ┌─────────────────────────┐  [Edit]    │
│    🔑 GH     │  │ Stripe Secret Key       │            │
│  ► 📁 Beta   │  └─────────────────────────┘            │
│  ► 📁 Gamma  │                                         │
│              │  Value                                  │
│  ─────────── │  ┌──────────────────────┐ [👁] [📋]    │
│  + New Proj  │  │ ●●●●●●●●●●●●●●●●●●● │              │
│              │  └──────────────────────┘               │
│              │                                         │
│              │  ▼ More Details                         │
│              │  ┌─────────────────────────────────┐    │
│              │  │ Environment   [prod]             │    │
│              │  │ Description   Payment processing │    │
│              │  │ Expires At    —                  │    │
│              │  │ URL           stripe.com         │    │
│              │  └─────────────────────────────────┘    │
│              │                                         │
│              │            [Delete Key] [Edit Key]      │
└──────────────┴─────────────────────────────────────────┘
```

#### Screen 3: Main Screen — iOS (NavigationStack + Sheet)
```
┌─────────────────────────┐
│  Vibe Pocket     [+] [⚙]│
│─────────────────────────│
│  🔍 Search              │
│─────────────────────────│
│  ▼ 📁 Project Alpha     │
│    🔑 Stripe Secret  [›]│
│    🔑 AWS Access Key [›]│
│    🔑 GitHub Token   [›]│
│  ─────────────────────  │
│  ► 📁 Project Beta      │
│  ► 📁 Project Gamma     │
│─────────────────────────│
│      + New Project      │
└─────────────────────────┘

Detail (push/sheet):
┌─────────────────────────┐
│  ← Alpha    [Edit] [⋯]  │
│─────────────────────────│
│  Stripe Secret Key      │
│                         │
│  Value                  │
│  ●●●●●●●●●●●●  [👁][📋]│
│                         │
│  ▼ More Details         │
│  ┌───────────────────┐  │
│  │ env  [prod]       │  │
│  │ desc Payment...   │  │
│  │ url  stripe.com   │  │
│  └───────────────────┘  │
└─────────────────────────┘
```

#### Screen 4: Settings Screen
```
Settings
├── Security
│   ├── Change Master Password
│   ├── Change PIN
│   ├── Face ID / Touch ID    [Toggle ON/OFF]
│   └── Auto-lock Timer       [1 min ▾]
│
├── Appearance
│   └── Color Mode            [System / Light / Dark]
│
├── Data
│   ├── Export Data           → Share Sheet (.vp file)
│   └── Import Data           → File Picker (.vp file)
│
└── About
    ├── Version               1.0.0
    ├── GitHub Repository     [Link]
    └── Licenses
```

### 8.3 Component Specifications

#### KeyRowView (Sidebar item)
```
[SF Symbol] [Name]                    [Expiry Badge?]
```
- SF Symbol: project icon tinted with the project's color
- Name: single line, truncated when long
- Expiry Badge: red if < 7 days, yellow if < 30 days

#### DetailView — Value Field
```
Value
┌──────────────────────────────┐
│ ●●●●●●●●●●●●●●●●●●●●●●●●● │  ← masked default
└──────────────────────────────┘
[👁 Reveal]  [📋 Copy]

State: Revealed →
┌──────────────────────────────┐
│ sk_live_abc123xyz789...      │  ← visible, monospace font
└──────────────────────────────┘
[👁 Hide]    [📋 Copy]          ← auto-hide after 30 seconds
```

#### Environment Badge
```
[dev]     → background: blue-10,   text: blue
[staging] → background: orange-10, text: orange
[prod]    → background: red-10,    text: red
[custom]  → background: gray-10,   text: gray
```

---

## 9. File Structure Project

```
VibePocket/
│
├── VibePocketApp.swift              ← App entry point
├── ContentView.swift                ← Root NavigationSplitView
│
├── Models/
│   ├── Profile.swift                ← @Model SwiftData (top-level vault grouping)
│   ├── Project.swift                ← @Model SwiftData
│   ├── APIKey.swift                 ← @Model SwiftData
│   ├── KeyEnvironment.swift         ← Enum
│   └── ExportSchema.swift           ← Codable structs for .vp file
│
├── Views/
│   ├── Auth/
│   │   ├── AuthView.swift           ← PIN + Biometric entry
│   │   ├── PINSetupView.swift       ← First launch PIN setup
│   │   └── MasterPasswordView.swift ← Master password fallback
│   │
│   ├── Main/
│   │   ├── SidebarView.swift        ← Tree list (projects + keys, profile-filtered)
│   │   ├── ProfileTabsView.swift    ← Top-level profile switcher
│   │   ├── DetailView.swift         ← Key detail panel
│   │   └── EmptyStateView.swift     ← No project/key selected
│   │
│   ├── Project/
│   │   ├── ProjectFormView.swift    ← Add / Edit project
│   │   └── IconColorPickerView.swift← SF Symbol + color picker
│   │
│   ├── Key/
│   │   ├── KeyFormView.swift        ← Add / Edit API key
│   │   └── ExpandableSection.swift  ← More Details accordion
│   │
│   ├── Settings/
│   │   ├── SettingsView.swift       ← Main settings
│   │   ├── SecuritySettingsView.swift
│   │   ├── AppearanceSettingsView.swift
│   │   ├── BackupSettingsView.swift ← Hourly auto-backup + restore
│   │   └── SyncSettingsView.swift   ← Opt-in folder sync toggle
│   │
│   └── Components/
│       ├── MaskedValueField.swift   ← Reveal/hide + copy
│       ├── EnvironmentBadge.swift   ← dev/staging/prod/custom badge
│       ├── ExpiryBadge.swift        ← Warning badge
│       ├── CopyButton.swift         ← Copy + auto-clear clipboard
│       └── VaultCommands.swift      ← Keyboard shortcuts (⌘N, ⌘D, ⌥⌘C, …)
│
├── Services/
│   ├── AuthService.swift            ← LocalAuthentication + Keychain + PIN
│   ├── EncryptionService.swift      ← CryptoKit AES-256-GCM
│   ├── ExportService.swift          ← Encode/decode .vp file
│   ├── ClipboardService.swift       ← Auto-clear clipboard
│   ├── DuplicateService.swift       ← Duplicate project / key
│   ├── VaultDataService.swift       ← SwiftData operations + orphan cleanup
│   ├── BackupService.swift          ← Hourly encrypted snapshots
│   ├── SyncService.swift            ← Folder-based .vp sync (opt-in)
│   └── ProfileService.swift         ← Profile CRUD + active profile
│
├── Utilities/
│   ├── KeychainHelper.swift         ← Keychain CRUD wrapper (ACL for biometry)
│   ├── ColorExtension.swift         ← Hex ↔ Color conversion
│   ├── DateExtension.swift          ← Expiry formatting helpers
│   ├── PlatformColors.swift         ← macOS/iOS color compatibility
│   ├── ViewModifiers.swift          ← Reusable modifiers (tree indent guides)
│   └── FocusedValues.swift          ← Focused bindings for keyboard commands
│
├── Resources/
│   ├── Assets.xcassets
│   │   ├── AppIcon.appiconset
│   │   └── AccentColor.colorset
│   ├── AppIcon.icon                 ← Source icon (copied to asset catalog)
│   ├── Info.plist                   ← UTI declarations for .vp files
│   └── VibePocket.entitlements      ← App Sandbox (no network)
│
└── Tests/
    ├── VibePocketTests/
    │   ├── AuthServiceTests.swift
    │   ├── EncryptionServiceTests.swift
    │   ├── ExportServiceTests.swift
    │   ├── KeychainHelperTests.swift
    │   ├── ClipboardServiceTests.swift
    │   ├── BackupServiceTests.swift
    │   ├── ProfileServiceTests.swift
    │   └── SyncServiceTests.swift
    └── VibePocketUITests/
        └── AuthFlowUITests.swift
```

---

## 10. Feature Roadmap

> Legend: ✅ done · 🟡 partial · ⬜ not started

### v1.0 — MVP (Mac First) — ✅ COMPLETE

- [x] Auth: Master Password setup + PIN + Face ID/Touch ID
- [x] CRUD: Project (name, SF Symbol, color)
- [x] CRUD: API Key (name, value, environment, description, expiresAt, URL)
- [x] Tree-view sidebar with expand/collapse
- [x] Value masking + reveal toggle + copy button
- [x] Expandable "More Details" section
- [x] Auto-lock (background + timer)
- [x] Export data to `.vp` (encrypted)
- [x] Import data from `.vp`
- [x] Light / Dark mode
- [x] Auto-clear clipboard (60 seconds)
- [x] macOS build: `.dmg` (see `scripts/build-dmg.sh`)

### v1.1 — iOS Support — ⬜ DEFERRED

iOS was dropped from `supportedDestinations` in v1.x to make ad-hoc code
signing work without a paid Apple Developer account. To re-enable, add iOS
back, get a Developer account, and split the layout into NavigationStack.

- [ ] Mac Catalyst build → iOS app
- [ ] NavigationStack for mobile layout
- [ ] Share Sheet integration for export
- [ ] Files app integration for import
- [ ] iOS App Store submission

### v1.2 — Enhancement — 🟡 PARTIAL

- [x] Global search across projects within the active profile
  *(does not yet span profiles — `SidebarView.searchable`)*
- [ ] Expiry local notifications *(only badges; no `UNUserNotificationCenter` yet)*
- [x] Drag & drop reorder for projects and keys *(`onMove` handlers in `SidebarView`)*
- [x] Duplicate key / project *(`DuplicateService` + sidebar context menu)*
- [x] Quick Copy via context menu *("Copy Value" in sidebar context menu + `⌥⌘C` shortcut)*
- [x] Keyboard shortcuts *(see `VaultCommands.swift`: ⌘N, ⇧⌘N, ⌘E, ⌘D, ⌥⌘C, ⌘⌫, ⌘⇧L, ⌘,)*

### v1.3 — Power Features — 🟡 PARTIAL

- [ ] Tags / label system
- [ ] Favorite / pinned keys
- [ ] Recently used section
- [ ] Password strength indicator for values
- [x] Custom environment labels *(`APIKey.customEnvironmentLabel` shown via `EnvironmentBadge`)*
- [x] Multiple vault support — re-scoped as **Profiles** *(top-level grouping above Project, see `Profile` model + `ProfileTabsView`)*

### v2.0 — Platform Expansion — ⬜ NOT STARTED

- [ ] Separate repo: Windows + Android version (Tauri + React)
- [ ] Cross-platform `.vp` format compatibility verified
- [ ] CLI tool for developers (`vp get <key-name>`)

### Implemented beyond the original roadmap

These shipped during v1.x development but weren't in the PRD when it was first
written. They unlock real workflows, so they're tracked here for transparency.

- ✅ **Provider + account email per key** — vendor / account metadata to make
  large vaults browsable (`APIKey.provider`, `APIKey.accountEmail`).
- ✅ **Hourly automatic backups + restore** — encrypted `.vp` snapshots in
  the app sandbox, with retention (last 24 hourly + 7 daily) and one-tap
  restore (`Services/BackupService.swift` + `BackupSettingsView`).
- ✅ **Opt-in folder sync** — write encrypted `.vp` to a user-picked folder
  (iCloud Drive / Dropbox / Google Drive) via security-scoped bookmark, with
  no network entitlement added (`Services/SyncService.swift` +
  `SyncSettingsView`). See §3 / §11 for the security implications.
- ✅ **VSCode-style indent guide lines** in the sidebar tree
  (`Utilities/ViewModifiers.swift` `treeIndentLine()`).
- ✅ **Lock/unlock animations + key selection transitions**
  (`ContentView.body`).
- ✅ **Orphaned-key auto-cleanup** — when a vault is reset, encrypted blobs
  that can no longer be decrypted are surfaced with an alert and removable
  with one tap (`VaultDataService` + ContentView alert).
- ✅ **`scripts/cleanup-finder.sh`** — clears stale `.app` entries from
  LaunchServices when `xcodebuild build` leaves duplicates around.
- ✅ **DMG installer + SHA-256 checksum** — `scripts/build-dmg.sh` bakes a
  universal-binary, ad-hoc-signed `.dmg` ready to attach to a GitHub Release.

---

## 11. Security Checklist

- [x] Master password is never stored in any form — only its PBKDF2 hash in Keychain
- [x] Derived key is never persisted to disk — re-derived on every unlock
- [x] Each encrypted value uses a unique per-entry nonce (no nonce reuse)
- [x] Decrypted plaintext never lands in SwiftData — memory only
- [x] Memory is zeroed out after value is hidden or app is locked
- [x] Clipboard auto-clears 60 seconds after a copy
- [ ] Screenshots disabled on the auth screen (iOS — deferred to v1.1)
- [x] App auto-locks when backgrounded
- [x] Lockout after 5 wrong PIN attempts (30-min cooldown)
- [x] Lockout after 3 wrong Master Password attempts (30-min cooldown)
- [x] `.vp` export file is encrypted before being written to disk
- [x] No network entitlement in App Sandbox (zero network access)
- [x] Biometric auth uses `LAContext.evaluatePolicy` (works with ad-hoc signing; no Apple Developer account required)
- [x] Hardened Runtime enabled for proper code signing behavior
- [x] App Transport Security is not relevant (zero networking)
- [x] Sync (if enabled): only uses a user-selected folder via security-scoped bookmark
- [x] Sync does NOT add a `com.apple.security.network.*` entitlement
- [x] Sync file `.vp` is encrypted before being written to the sync folder (same as export)
- [x] Sync metadata (timestamps, file sizes) can be observed by the cloud provider — surfaced to the user in the UI

---

## 12. Open Source Strategy

### Repository Structure
```
github.com/adryndian/vibe-pocket
├── README.md          ← Setup guide, screenshots, feature list
├── CONTRIBUTING.md    ← How to contribute
├── LICENSE            ← MIT License
├── SECURITY.md        ← Responsible disclosure policy
├── CHANGELOG.md       ← Version history
├── project.yml        ← XcodeGen specification
├── scripts/
│   ├── install.sh     ← Build + test + install to /Applications
│   ├── build-dmg.sh   ← Universal binary + compressed DMG + SHA-256
│   └── cleanup-finder.sh ← Remove stale xcodebuild entries from LaunchServices
├── .github/
│   ├── workflows/
│   │   └── build.yml  ← CI: build + test on PR
│   └── ISSUE_TEMPLATE/
│       ├── bug_report.md
│       └── feature_request.md
└── VibePocket/        ← Xcode project
```

### Release Strategy
- GitHub Releases for `.dmg` distribution (Mac) and `.ipa` sideload (iOS)
- App Store submission at v1.1 (once Mac Catalyst is stable)
- Semantic versioning: `v1.0.0`, `v1.1.0`, etc.
- Homebrew Cask for Mac: `brew install --cask vibe-pocket`

---

## 13. Development Timeline

| Phase | Scope | Estimate |
|---|---|---|
| **Phase 0** | Set up Xcode project, SwiftData schema, folder structure | 1 day |
| **Phase 1** | Auth system (Master Password + PIN + Biometric) | 3–4 days |
| **Phase 2** | Core CRUD (Project + APIKey) + SwiftData integration | 3–4 days |
| **Phase 3** | UI: Sidebar tree + Detail panel (macOS) | 4–5 days |
| **Phase 4** | Encryption service + secure memory handling | 2–3 days |
| **Phase 5** | Export / Import `.vp` file | 2 days |
| **Phase 6** | Settings screen + auto-lock + clipboard service | 2 days |
| **Phase 7** | Polish: animations, dark mode, keyboard shortcuts | 2–3 days |
| **Phase 8** | Testing + bug fixes + README + GitHub release | 3 days |
| **Total** | **v1.0 macOS** | **~22–26 days** |

---

## 14. Definition of Done (v1.0)

Version 1.0 ships when all of the following hold:

1. The user can set up Master Password, PIN, and Face ID / Touch ID on first launch
2. The user can create, edit, and delete Projects with custom SF Symbol and color
3. The user can add, edit, delete, and copy API keys
4. API key values are masked by default and visible only after the user taps Reveal
5. The "More Details" section is expandable and collapsible
6. Export produces an encrypted `.vp` file that can be re-opened with the password
7. Import from a `.vp` file restores all data
8. Auto-lock fires when the app is backgrounded
9. Clipboard auto-clears 60 seconds after a copy
10. The app runs smoothly on macOS 14+ in both Light and Dark mode
11. All unit tests for EncryptionService and ExportService pass
12. README is published on GitHub with screenshots and install instructions

---

*This is a living document. Update it whenever a design or technical decision changes.*
