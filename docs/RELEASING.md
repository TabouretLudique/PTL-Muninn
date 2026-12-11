# Making the download

How the PTL Muninn that anyone can download is made: one app that carries its own
Python and ExifTool, signed with Pierre's Developer ID, notarized by Apple, in a
disk image to drag to Applications, attached to a GitHub release.

## Once per Mac: the certificate and the notary password

Both are Pierre's to make: they belong to his Apple developer account.

1. **A Developer ID Application certificate.** It is what macOS checks before it
   opens an app downloaded from a website. The "Apple Development" certificates
   already on the Mac are for apps run from Xcode and cannot be notarized.
   In Xcode: Settings, Accounts, the Apple ID, the team (P.T. Lambert LLC or the
   personal team, the one with the paid membership), Manage Certificates, the
   + button, **Developer ID Application**. Only the account holder of the team
   can make one. Check:
   ```bash
   security find-identity -v -p codesigning | grep "Developer ID Application"
   ```
2. **A notary profile.** On https://account.apple.com, Sign-In and Security,
   App-Specific Passwords, make one named "notarytool". Then, in Terminal, with
   the Apple ID and the team ID of the certificate (the letters in brackets):
   ```bash
   xcrun notarytool store-credentials muninn-notary --apple-id YOUR_APPLE_ID --team-id YOUR_TEAM_ID
   ```
   It asks for the app-specific password and keeps it in the keychain.

## Each version

1. Raise `__version__` in `engine/muninn/__init__.py` (the app takes its
   version from there), commit, and push.
2. Build, sign and notarize:
   ```bash
   app/package.sh
   ```
   It builds the window for Apple Silicon and Intel, downloads Python and
   ExifTool the first time (each file is checked against the SHA-256 written in
   `app/packaging/deps.env`), puts them inside the app, checks that the engine
   starts with them, signs every piece from the inside out, sends the app to
   Apple, staples the ticket, makes the disk image, and sends and staples that
   too. Notarizing takes a few minutes each time. At the end:
   `app/build/dist/PTL-Muninn-<version>.dmg`, with its SHA-256 beside it.
   It refuses files that are not committed. Keep the Mac awake and unlocked
   until it ends: with the screen locked, `notarytool` cannot read its saved
   profile and stops with "No Keychain password item found" (seen on
   2026-12-11). Unlock and run it again; the profile does not need to be
   stored again.
3. Try the disk image: open it, drag the app to Applications, open it, read a
   card.
4. Publish:
   ```bash
   app/publish.sh            # a draft, seen only on GitHub until published there
   app/publish.sh --public   # public at once
   ```
   It refuses a disk image that is not notarized, a commit that is not on
   GitHub, a version that already has a release, and a public release of a
   private repository. It asks before it sends anything.

## The link for the website

The disk image is sent as `PTL-Muninn.dmg`, a name that never changes, so this
link always gives the newest public version:

    https://github.com/commandantp/PTL-Muninn/releases/latest/download/PTL-Muninn.dmg

The repository must be public for people to download from it.

## Trial builds

- With no Developer ID certificate, `app/package.sh` signs the app for this Mac
  only and names the disk image `...-not-notarized.dmg`. It opens on this Mac,
  and macOS refuses it on any other.
- `MUNINN_SIGN_IDENTITY="Apple Development: ..."` signs with that certificate
  and the hardened runtime, without notarizing: the closest trial to the real
  thing before the Developer ID certificate exists.
- `MUNINN_SKIP_NOTARIZE=1` signs with the Developer ID and sends nothing to
  Apple.
- `MUNINN_TEST_INTEL=1` also runs the Intel half of the engine through Rosetta.
  macOS then warns that "PTL Muninn" includes a component that will not open in
  macOS 28: that warning is about the trial, not the app. On an Apple Silicon
  Mac the app never uses Rosetta.

## What is inside the app

```
PTL Muninn.app/Contents/
├── MacOS/PTLMuninn                    the window
├── MacOS/muninn-cards                 opens Muninn when a memory card goes in (off until turned on)
├── MacOS/muninn-engine                Python 3.14, Apple Silicon and Intel
├── Frameworks/python-lib-dynload/     the compiled modules of Python
├── Resources/python/lib/python3.14/   the standard library (lib-dynload points to Frameworks)
├── Resources/engine/muninn/           the engine, compiled once at build time
├── Resources/exiftool/                ExifTool, run with the Perl of macOS
├── Resources/profiles/                the setups
├── Resources/THIRD-PARTY-NOTICES.txt  the licenses of Python and ExifTool
└── Library/LaunchAgents/              how macOS starts muninn-cards at login, once the switch is on
```

The window starts `muninn-engine` with `PYTHONHOME` on the standard library of
the app, the user's own Python packages ignored, and the folder of the app's
ExifTool first in `PATH` (`EngineLocation` in `EngineClient.swift`). A build
from `app/build.sh` has none of this and uses the Python of the Mac, as before.

To move to a newer Python or ExifTool: change the version, the address and the
SHA-256 together in `app/packaging/deps.env`, from the checksums each project
publishes, and run `app/package.sh`.
