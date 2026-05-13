# Contributing to Vibe Pocket

Thanks for your interest in contributing! Vibe Pocket is a security-focused,
local-first developer tool, so we hold contributions to a higher-than-usual
standard for crypto, secrets handling, and code clarity.

## Quick start

```bash
git clone https://github.com/<your-username>/vibe-pocket.git
cd vibe-pocket

# Install xcodegen if you don't have it
brew install xcodegen

# Generate the Xcode project from project.yml
xcodegen generate

# Open in Xcode
open VibePocket.xcodeproj
```

Build & run unit tests from the command line:

```bash
xcodebuild -project VibePocket.xcodeproj \
  -scheme VibePocket \
  -destination 'platform=macOS' \
  -configuration Debug \
  test CODE_SIGNING_ALLOWED=NO
```

## Ground rules

1. **Read [`CLAUDE.md`](CLAUDE.md) and [`rules.md`](rules.md) first.** They
   describe the architecture, security rules, and code style. The PRD is in
   [`vibe-pocket-prd.md`](vibe-pocket-prd.md).
2. **No third-party dependencies** unless absolutely necessary. We rely on
   Apple frameworks only.
3. **No network access.** The App Sandbox has no `com.apple.security.network.*`
   entitlements. PRs that add them will be rejected unless they're behind a
   feature flag with a strong justification.
4. **Don't log secrets.** Use `os.Logger` with `.private` privacy markers for
   anything sensitive. Never `print()` decrypted values.
5. **Test the security-critical paths.** Anything touching `EncryptionService`,
   `AuthService`, or the export/import format must have unit tests.

## Pull request checklist

Before opening a PR, please make sure:

- [ ] `xcodebuild build` passes with zero warnings
- [ ] `xcodebuild test` passes (all unit tests green)
- [ ] You haven't introduced new third-party dependencies
- [ ] You haven't loosened the security model (see `rules.md` §E)
- [ ] User-facing strings are in English
- [ ] You updated `CHANGELOG.md` under `[Unreleased]`
- [ ] Commit messages follow the convention: `<type>: <summary>` where type
      is `feat`, `fix`, `refactor`, `test`, `docs`, `chore`, or `ci`

## Code style

- Indent: 4 spaces.
- Line length: ≤ 120 characters.
- One type per file (except small private helpers).
- Follow SwiftUI conventions in `rules.md` §C.
- Use `@Observable` over `ObservableObject`.
- Use Swift Testing (`@Test`, `#expect`) for new tests, not XCTest.

## Security disclosures

Found a vulnerability? **Please don't open a public issue.** See
[`SECURITY.md`](SECURITY.md) for the responsible disclosure process.

## Feature requests vs bug reports

- **Bug report:** Use the bug report issue template, include macOS / iOS
  version, Vibe Pocket version, and reproduction steps.
- **Feature request:** Open a discussion first if the feature is large.
  Cross-check the [roadmap](vibe-pocket-prd.md#10-feature-roadmap) to see if
  it's already planned.

## License

By contributing, you agree your contributions will be licensed under the MIT
License (see [`LICENSE`](LICENSE)).
