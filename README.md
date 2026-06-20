# GhostKey

**An offline-first, encrypted password manager.** Your secrets never leave the
device unencrypted — there are no servers, no accounts, and no recovery. If you
forget your master password, the data is mathematically gone. That's the point.

> ⚠️ **Status: pre-release (v0.1.0).** GhostKey has not been independently
> audited. Use it at your own risk and read [Security notes](#security-notes)
> before trusting it with real credentials.

---

## Features

- **Strong cryptography** — master password stretched with **Argon2id**
  (memory-hard KDF); vault entries sealed with **AES-256-GCM** authenticated
  encryption. Each entry is encrypted *before* it touches disk.
- **Biometric unlock, hardware-bound** — the vault key is wrapped by a
  hardware-backed key (Android Keystore RSA / iOS Secure Enclave EC) that the OS
  only releases to a live fingerprint/face. The stored blob is useless without a
  biometric on the device.
- **Brute-force protection** — exponential lockouts that survive an app kill or
  reboot.
- **Auto-lock** — the vault locks on inactivity and when the app is backgrounded.
- **Screen privacy** — `FLAG_SECURE` on Android (no screenshots / recents
  preview); screenshot protection on iOS.
- **Breach checks** — optional Have I Been Pwned lookups using the
  **k-anonymity** API; only the first 5 chars of a password's SHA-1 hash ever
  leave the device.
- **Password generator** with configurable length and character classes.
- **Encrypted import/export** — backups are sealed under your vault key; plain
  CSV import is supported for migrating from other managers.

---

## Install

### Option A — Download the app (Android)

1. Go to the [**Releases**](../../releases) page.
2. Download the latest `GhostKey.apk`.
3. On your phone, open the file and allow installation from your browser/file
   manager when prompted ("Install unknown apps").

> iOS is not distributed as a download — Apple requires apps to be installed via
> Xcode or the App Store. Build from source (below) on a Mac to run it on iPhone.

### Option B — Build from source

**Prerequisites**
- [Flutter SDK](https://docs.flutter.dev/get-started/install) (stable channel;
  Dart `>=3.10`)
- Android: Android Studio + an SDK/emulator, or a physical device with USB
  debugging
- iOS: macOS + Xcode (iOS device or simulator)

**Steps**
```bash
# 1. Clone
git clone https://github.com/RyanG0nzales/ghostkey.git
cd ghostkey

# 2. Fetch dependencies
flutter pub get

# 3. Run on a connected device or emulator
flutter devices            # see what's available
flutter run                # pick a device, or: flutter run -d <device-id>
```

**Build a release binary**
```bash
# Android APK (output: build/app/outputs/flutter-apk/GhostKey.apk)
flutter build apk --release

# Android App Bundle (for Play Store)
flutter build appbundle --release

# iOS (run on macOS, then archive in Xcode)
flutter build ios --release
```

> **Note on signing:** without an `android/key.properties` file the release build
> falls back to the **debug** signing key (fine for sideloading/testing, not for
> publishing). To sign properly, copy `android/key.properties.example` to
> `android/key.properties` and fill in your keystore details — see that file for
> the `keytool` command. `key.properties` and keystores are git-ignored.

---

## First run

1. **Onboarding** — choose a master password (minimum 12 characters). It is never
   stored; only a verifier derived from it is kept, so an attacker can't recover
   the password from the device.
2. Add entries, or import an encrypted export / CSV from **Settings → Backup**.
3. (Optional) Enable **biometric unlock** in Settings — arm it by locking once and
   unlocking with your password.

To test biometrics on an **Android emulator**, enrol a fingerprint in
*Settings → Security*, then simulate a touch from your terminal:
```bash
adb -s emulator-5554 emul finger touch 1
```

---

## Security notes

GhostKey is a personal/portfolio project and is **not independently audited**.
Known caveats (see [`GhostKey.txt`](GhostKey.txt) for the full list):

- **Root/jailbreak detection is a stub.** Any client-side check is bypassable;
  the real protection is Argon2id + AES-GCM, not refusing to run on a rooted
  device.
- **Release builds are debug-signed** unless you add your own keystore (above).
- The **native biometric paths** (Android Keystore / iOS Secure Enclave) should
  be built and tested on real hardware — the iOS Secure Enclave does not exist on
  the simulator (it falls back to a software key there).
- Import/export uses the clipboard rather than a file picker (fewer permissions);
  copied secrets are auto-cleared after a timeout.

Found a security issue? Please open an issue — or, for anything sensitive, avoid
filing public details and describe it privately.

---

## Tech stack

Flutter · Riverpod · go_router · `cryptography` (Argon2id/AES-GCM) ·
`flutter_secure_storage` · Hive · `local_auth` · `http` (HIBP only).

## License

No license is currently specified, which means **all rights reserved** by
default. If you want others to reuse the code, add a license (e.g. MIT) — I can
help with that.
