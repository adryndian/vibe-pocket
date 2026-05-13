# CLAUDE.md — Vibe Pocket

> Project context for AI coding agents (Claude, Devin, Cursor, etc.).
> Read this file BEFORE making any changes to the codebase.

---

## 1. What is Vibe Pocket

**Vibe Pocket** is a native Apple app (macOS-first, iOS via Mac Catalyst) for storing API keys, tokens, and developer secrets in a way that is **local-first**, **fully offline**, and **end-to-end encrypted**.

- **Tagline:** "Pocket-sized vault for your API keys."
- **Target user:** Indie / full-stack developers with 50–200+ secrets scattered across many projects.
- **License:** MIT (open source).
- **Status:** v1.x stable for personal daily use; not yet production-grade for critical secrets.

Full PRD: [`vibe-pocket-prd.md`](vibe-pocket-prd.md)

---

## 2. Tech Stack (NON-NEGOTIABLE)

| Layer | Tech | Version |
|---|---|---|
| Language | **Swift 6** | strict concurrency ON |
| UI | **SwiftUI** (native, no UIKit/AppKit in shared code) | iOS 17+ / macOS 14+ |
| Persistence | **SwiftData** (`@Model`) | not Core Data |
| Crypto | **CryptoKit** (AES-256-GCM) | Apple framework |
| Auth | **LocalAuthentication** (Face ID / Touch ID) + **Security** (Keychain) | |
| IDE | **Xcode 16+** (developed against 26.x) | |
| Project Gen | **XcodeGen** (`project.yml` → `.xcodeproj`) | |
| CI | GitHub Actions + Fastlane | future |

**Do NOT change the stack without discussion.** No React Native, Flutter, Electron, etc.

---

## 3. Architecture in Brief

```
VibePocketApp (entry)
   │
   ├── AuthService ── LocalAuthentication + KeychainHelper
   │      │
   │      ▼ derived key (PBKDF2, 100k iter, SHA-256)
   │
   ├── EncryptionService ── CryptoKit AES-256-GCM (per-entry nonce)
   │
   ├── SwiftData ModelContainer (Profile, Project, APIKey)
   │
   ├── ContentView
   │      ├── ProfileTabsView (top tabs)
   │      ├── SidebarView (tree: projects → keys, filtered by active profile)
   │      └── DetailView (key detail + masked value)
   │
   └── Settings (Security / Appearance / Backup / Sync / Data)
```

### Core security rules
1. **The master password is never stored** — only its PBKDF2 hash sits in Keychain.
2. **Decrypted plaintext never lands in SwiftData** — it lives in memory only while the user has reveal toggled on.
3. **Per-entry nonce** for AES-GCM (12 bytes random) — never reuse a nonce.
4. **Auto-clear**: clipboard 60s, revealed value 30s, auto-lock on background.
5. **No network entitlement** at all. The App Sandbox must not have `com.apple.security.network.client` or related keys.

---

## 4. File Structure (mirrors PRD §9)

```
VibePocket/
├── VibePocketApp.swift
├── ContentView.swift
├── Models/            (Profile, Project, APIKey, KeyEnvironment, ExportSchema)
├── Views/
│   ├── Auth/          (AuthView, PINSetupView, MasterPasswordView)
│   ├── Main/          (SidebarView, DetailView, ProfileTabsView, EmptyStateView)
│   ├── Profile/       (ProfileFormView)
│   ├── Project/       (ProjectFormView, IconColorPickerView)
│   ├── Key/           (KeyFormView, ExpandableSection)
│   ├── Settings/      (SettingsView, Security/Appearance/Backup/Sync subviews)
│   └── Components/    (MaskedValueField, EnvironmentBadge, ExpiryBadge, CopyButton)
├── Services/          (Auth, Encryption, Profile, Backup, Sync, Export, Clipboard, Duplicate, VaultData)
├── Utilities/         (KeychainHelper, ColorExtension, DateExtension, ViewModifiers, FocusedValues, PlatformColors)
├── Resources/         (Assets.xcassets, AppIcon.icon, Info.plist, entitlements)
└── Tests/
```

**Always follow this structure.** Don't add new top-level folders without updating PRD §9.

---

## 5. Roadmap Phases (work in order)

| Phase | Scope | Key files |
|---|---|---|
| **0** | Set up XcodeGen + SwiftData schema | `project.yml`, `Models/*` |
| **1** | Auth (Master Password + PIN + Biometric) | `Services/AuthService.swift`, `Views/Auth/*` |
| **2** | CRUD Project + APIKey | `Views/Project/*`, `Views/Key/*` |
| **3** | Sidebar tree + Detail panel (macOS) | `Views/Main/*` |
| **4** | EncryptionService + secure memory | `Services/EncryptionService.swift` |
| **5** | Export / Import `.vp` | `Services/ExportService.swift`, `Models/ExportSchema.swift` |
| **6** | Settings + auto-lock + clipboard | `Views/Settings/*`, `Services/ClipboardService.swift` |
| **7** | Polish: animations, dark mode, keyboard shortcuts | — |
| **8** | Testing + README + GitHub release | `Tests/*`, `README.md` |

**Definition of Done v1.0** lives in PRD §14 — make sure all 12 items are ✓ before tagging `v1.0.0`.

---

## 6. `.vp` Export Format

JSON structure: see PRD §6.3. Essentials:
- `version`, `algorithm: "AES-256-GCM"`, `kdf: "PBKDF2-SHA256"`, `kdf_iterations: 100000`, `salt` (base64).
- Each key has: `encryptedValue`, `nonce`, `tag` (all base64).
- File extension is `.vp`, content type `com.vibepocket.vp` (declared in Info.plist).

---

## 7. Build & Run

```bash
# Generate the Xcode project from project.yml
xcodegen generate

# CLI build
xcodebuild -scheme VibePocket -destination 'platform=macOS' build

# Open in Xcode
open VibePocket.xcodeproj
```

**Min target:** macOS 14 (Sonoma), iOS 17. Don't lower the deployment target — we need SwiftData and the latest SwiftUI APIs.

---

## 8. Testing

- Unit tests are mandatory for `EncryptionService`, `ExportService`, `AuthService` (PBKDF2 derivation, nonce uniqueness, tampering detection).
- A minimal UI test covers first-launch onboarding.
- Run: `xcodebuild test -scheme VibePocket -destination 'platform=macOS'`.

---

## 9. When Adding a New Feature

1. **Check the PRD first** — does it belong in v1.0 / v1.1 / v1.2? Don't ship v1.3+ work before v1.0 is locked down.
2. Update `rules.md` if you introduce a new convention.
3. Follow the folder structure in PRD §9.
4. Write tests alongside (or before) the implementation — TDD-ish for the service layer.
5. After finishing, run `xcodebuild build` and `xcodebuild test`.

---

## 10. Things to Avoid

- ❌ Storing plaintext API keys in any `@Model` SwiftData entity
- ❌ Adding any network dependency
- ❌ Logging values / secrets to the console (even in debug builds)
- ❌ Writing decrypted values to disk (file, UserDefaults, SwiftData)
- ❌ Using `print()` for debugging — use `os.Logger` with `.private` for sensitive data
- ❌ Changing the `.vp` export signature without bumping the `version` field
- ❌ Reusing AES-GCM nonces (always generate a fresh `AES.GCM.Nonce()`)

---

## 11. Quick References

- PRD: `vibe-pocket-prd.md`
- Code conventions: `rules.md`
- Apple SwiftData: https://developer.apple.com/documentation/swiftdata
- Apple CryptoKit: https://developer.apple.com/documentation/cryptokit
- LocalAuthentication: https://developer.apple.com/documentation/localauthentication

---

*This file is a living document. Update it whenever an architectural decision changes.*
