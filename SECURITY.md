# Security Policy

## Threat model

Vibe Pocket is a **local-first**, **fully offline** secrets vault. The threat
model it defends against:

| Threat | Defense |
|---|---|
| Casual access to an unlocked Mac/iPhone | Auto-lock on background, configurable timer, ⌘⇧L to lock now |
| Stolen device with disk image | AES-256-GCM encryption at rest, master password never stored |
| Cloud / network exfiltration | App Sandbox with **no network entitlements** — guaranteed offline |
| Brute-force PIN / password | PBKDF2-SHA256 with 100k iterations, lockout after 3 wrong master password / 5 wrong PIN |
| Tampering with encrypted blobs | AES-GCM authentication tag detects any bit flip |
| Clipboard scraping | Automatic clipboard clear 60s after copy |
| Shoulder-surfing the screen | Value masked by default, reveal auto-hides in 30s |
| Backup snooping | Keychain items use `WhenUnlockedThisDeviceOnly` — never sync to iCloud / backups |

What Vibe Pocket does **not** protect against:

- An attacker with full root / kernel access to your device (no app can defend against this)
- An attacker who knows your master password
- Memory inspection while the vault is unlocked (the AES key lives in process memory)
- Hardware key-loggers
- Compromised Xcode / Swift toolchains supply chain

## Reporting a vulnerability

Please report security vulnerabilities **privately**. Do **not** open a public
GitHub issue for security bugs.

Preferred channels (in order):

1. **GitHub security advisory** — use the repository's "Security" tab →
   "Report a vulnerability". This is the preferred channel.
2. If GitHub is unavailable, contact the maintainer privately. Replace this
   placeholder with a real email or PGP-keybase handle when you publish:
   `security@<your-domain>`.

When reporting, please include:

- A clear description of the issue
- Steps to reproduce
- Impact assessment (what an attacker could achieve)
- Any proposed fix

We commit to:

- Acknowledging your report within **3 business days**
- Providing an initial assessment within **7 business days**
- Releasing a fix in the next patch version
- Crediting you in `CHANGELOG.md` (unless you prefer to stay anonymous)

## Supported versions

Only the latest minor version receives security fixes during the 1.x series.

| Version | Supported |
|---|---|
| 1.x latest | ✅ |
| older | ❌ |

## Cryptography

- **Symmetric encryption:** AES-256-GCM via Apple `CryptoKit`
- **Key derivation:** PBKDF2-HMAC-SHA256 with **100,000 iterations**, 16-byte
  random salt per vault
- **Nonce:** 12-byte random nonce generated fresh per encryption (no reuse)
- **Auth tag:** 16-byte GCM tag verified on every decrypt
- **Verifier:** SHA-256(password ‖ salt) stored in Keychain — never the
  password itself

If you spot a flaw in the crypto construction, please report it via the
channels above.
