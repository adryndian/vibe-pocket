# rules.md — Vibe Pocket Coding Rules

> Explicit rules to follow whenever you write or modify code.
> If a rule here conflicts with the PRD, **the PRD wins** — but raise the
> conflict so we can reconcile.

---

## A. Language & Versions

1. **Swift 6** with strict concurrency (`-strict-concurrency=complete`).
2. Min deployment: **macOS 14**, **iOS 17**. Don't lower this.
3. Only use APIs available in those targets. No `@available` workarounds for older OSes.
4. **Don't** import `UIKit` in shared files (use `#if os(iOS)`) or `AppKit` in shared files (use `#if os(macOS)`). Default is **SwiftUI only**.

---

## B. File Structure & Naming

1. **One type per file**, except small private helper types (<20 lines).
2. Filename = primary type name (`AuthService.swift` contains `class AuthService`).
3. Folders follow PRD §9 — don't add new ones without updating the PRD.
4. Suffix conventions: View → `View` (`SidebarView`), Service → `Service`. Models have no suffix.
5. Test file: `<TargetType>Tests.swift` under `Tests/VibePocketTests/`.

---

## C. SwiftUI Conventions

1. Views are **value types (`struct`)** that conform to `View`.
2. State management:
   - `@State` for local UI state.
   - `@Bindable` (SwiftData) or `@Binding` for passing state.
   - `@Observable` for view models / services consumed by multiple views.
   - `@Environment` for shared dependencies (ModelContext, AuthService, etc.).
3. **Don't** put business logic inside a View `body`. All logic lives in services / models.
4. `body` should be short — extract a subview if it grows past ~30 lines.
5. Every new View gets a `#Preview { }` macro.
6. Form inputs use `LabeledContent` or a consistent `Form` style.

---

## D. SwiftData

1. All models live under `Models/` as `@Model class`.
2. `id: UUID` is always present, defaulting to `UUID()`.
3. Cascade relationships are explicit: `@Relationship(deleteRule: .cascade)`.
4. **Never** persist sensitive plaintext in `@Model`. Only `encryptedValue: Data`, `nonce: Data`, `tag: Data`.
5. Read `ModelContext` via `@Environment(\.modelContext)`. Don't hold manual references.
6. Each user-driven mutation ends with `try modelContext.save()` (don't save per keystroke).

---

## E. Security (CRITICAL)

1. The **master password** lives in memory only as a `String` during unlock. After deriving the key, zero out the string.
2. The **derived key** lives in memory as a `SymmetricKey` — never written to disk, UserDefaults, SwiftData, or logs.
3. **Nonce** for AES-GCM: always a fresh `AES.GCM.Nonce()` per encrypt. No caching, no reuse.
4. **PBKDF2** parameters are fixed: SHA-256, **100_000** iterations, 16-byte random salt per vault (stored in Keychain).
5. **Keychain access** uses `kSecAttrAccessibleWhenUnlockedThisDeviceOnly` (so items don't follow iCloud Backup).
6. **Logging**: never log sensitive values. Use `Logger(subsystem:)` from the `os` framework. For debug, use `.private` interpolation:
   ```swift
   logger.debug("decrypted name=\(name, privacy: .private)")
   ```
7. **Clipboard**: after `setString`, schedule a clear via `Task` with a 60-second delay. Verify the clipboard still holds our value before clearing.
8. **Auto-lock**: observe `ScenePhase` → on `.background`, lock immediately. Plus a timer-based lock per the user's setting.
9. **Reveal value**: revert to masked automatically 30 seconds after reveal.
10. **App Sandbox**: no `com.apple.security.network.*` entitlement. The app must not access the internet at all.

### E.bis Sync (opt-in, user-controlled folder)

11. Sync may **only write to a folder the user picked** via `NSOpenPanel` / `fileImporter`. Folder access is persisted via a **security-scoped bookmark** (`URL.bookmarkData(options: .withSecurityScope)`).
12. Resolve the bookmark with `URL(resolvingBookmarkData:options:.withSecurityScope)` at startup. Bracket access with `startAccessingSecurityScopedResource()` / `stopAccessingSecurityScopedResource()`.
13. **Never** add `com.apple.security.network.*`. The user's cloud client handles the network — the app only writes a file to disk.
14. Files written into the sync folder **must be encrypted `.vp`** with the same format as Export (see PRD §6.3). No plaintext metadata.
15. Sync writes **must be debounced** (≥ 5 seconds after the last change) to avoid file thrash and waste of cloud bandwidth.
16. **Conflict resolution v1.x**: timestamp-based per record (newer `updatedAt` wins). When the remote file is newer than our last write, the user is shown an explicit "Pull / Keep local" choice.
17. **Don't** make sync silent — the user must always see status (last sync time, error, file path) in Settings.

---

## F. Encryption Service Contract

`EncryptionService` exposes the following minimal API:

```swift
protocol EncryptionServicing {
    func deriveKey(from password: String, salt: Data) throws -> SymmetricKey
    func encrypt(_ plaintext: String, using key: SymmetricKey) throws -> SealedValue
    func decrypt(_ sealed: SealedValue, using key: SymmetricKey) throws -> String
}

struct SealedValue {
    let ciphertext: Data
    let nonce: Data   // 12 bytes
    let tag: Data     // 16 bytes
}
```

- `deriveKey` uses PBKDF2 (CommonCrypto's `CCKeyDerivationPBKDF`) or an equivalent.
- `encrypt` / `decrypt` use `AES.GCM.seal` / `AES.GCM.open`.
- A failed decrypt must `throw` — never return an optional. Tampering must be caught via the auth tag.

---

## G. Error Handling

1. Define domain errors as `enum` conforming to `LocalizedError`:
   ```swift
   enum AuthError: LocalizedError {
       case wrongPassword
       case lockedOut(until: Date)
       case biometricUnavailable
       var errorDescription: String? { ... }
   }
   ```
2. Service throws → View catches in `.task` / `do-catch` → surfaces via `.alert`.
3. **Never** silent-catch (`try? ...`) crypto / auth operations. Always propagate.
4. User-facing messages are in English (we ship internationally).

---

## H. Concurrency

1. Use **Swift Concurrency** (`async/await`, `Task`, `actor`). No new GCD code.
2. UI updates on `@MainActor` — services that touch UI are tagged `@MainActor` or hop with `await MainActor.run`.
3. Long-running crypto ops (PBKDF2) run on a background `Task` and return to the main actor for state updates.
4. `Task` instances launched from a View should be cancelled on disappear if needed (`.task` modifier handles this for you).

---

## I. UI / Design System (PRD §8.1)

| Token | Value |
|---|---|
| Card corner radius | 8pt |
| Panel corner radius | 12pt |
| Badge corner radius | 6pt |
| Spacing grid | 8pt |
| Font | SF Pro (system default) |
| Icons | SF Symbols 5 only |
| Accent | `.accentColor` (Apple blue), per-project user-defined color |

**Environment badge colors** (use `.opacity(0.10)` for backgrounds):
- `dev` → `.blue`
- `staging` → `.orange`
- `prod` → `.red`
- `custom` → `.gray`

**Expiry badge:**
- `< 7 days` → red
- `< 30 days` → yellow
- otherwise → hidden

---

## J. Testing

1. Every **service** needs unit tests. Coverage target: 80%+ for `EncryptionService`, `ExportService`, `AuthService`.
2. Crypto tests must include:
   - Round-trip encrypt → decrypt
   - Tampering detection (modify ciphertext / nonce / tag → expect throw)
   - Nonce uniqueness across N encrypts (≥ 1000)
   - PBKDF2 determinism with the same salt
3. UI tests: at minimum, the first-launch onboarding flow.
4. Test framework: **Swift Testing** (`@Test`, `#expect`) — not XCTest, except for UI tests (XCUITest).

---

## K. Git & Commits

1. Commit message style:
   ```
   <type>: <short summary>

   <optional body>
   ```
   Types: `feat`, `fix`, `refactor`, `test`, `docs`, `chore`, `ci`.
2. Branches: `feat/<scope>`, `fix/<scope>`. Main = `master`.
3. **Don't commit** `*.xcodeproj/xcuserdata/`, `DerivedData/`, `.DS_Store`. (Already in `.gitignore`.)
4. **Never commit** files containing real secrets / keys, even for testing.

---

## L. Code Style

1. Indent: 4 spaces.
2. Line length: target ≤ 120 characters.
3. Trailing closures only when there's a single closure and the call is unambiguous.
4. Prefer `let` everywhere. Use `var` only when mutation is required.
5. `struct` over `class` unless reference identity is required (e.g. `@Observable` view model, `@Model`).
6. **Never** force-unwrap (`!`) in production code, except for constants guaranteed valid (e.g. `URL(string: "...")!` literal). Use `guard let` / `if let`.
7. `// MARK:` to segment long files.
8. Clear all Xcode warnings every session — zero-warning policy.

---

## M. Dependencies

1. **Default zero third-party deps.** Apple frameworks only.
2. To add a new dependency, it must:
   - Use MIT / Apache-2.0 / BSD license
   - Be maintained (commits within the last 6 months)
   - Have a strong reason (no Apple equivalent)
   - Be discussed before being added to `project.yml` / `Package.swift`.

---

## N. Open Source Hygiene

1. Every source file gets a license header:
   ```swift
   //  <filename>
   //  Vibe Pocket
   //  Licensed under the MIT License.
   ```
   (Optional during v1.0 boilerplate; mandatory before public release.)
2. README must include screenshots, install guide, and security model.
3. `SECURITY.md` is required before public release with a responsible-disclosure address.

---

## O. Definition of Done per Task

Before marking a task `done`:
- [ ] Code compiles without warnings via `xcodebuild build`
- [ ] Relevant tests pass (`xcodebuild test`)
- [ ] No sensitive plaintext in any file or log
- [ ] SwiftUI Preview renders without errors (if it's a View)
- [ ] `CLAUDE.md` / `rules.md` updated if you introduced a new convention

---

*These rules are a living document. Add or change them via a PR that explains the rationale.*
