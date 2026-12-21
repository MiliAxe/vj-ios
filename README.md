# vj-ios

Native SwiftUI companion app for [`vj`](https://github.com/MiliAxe/vj) targeting iOS & iPadOS with Liquid Glass styling on iOS 26 / iPadOS 26 (and clean material fallback on iOS 17–18).

## Features
- **Timeline**: Browse, search, filter by `#tag` or GPG status, view storyboards, delete entries.
- **Record & Upload Queue**: `AVCaptureSession` camera capture, live retro OSD viewfinder overlay, PhotosPicker video import, metadata composer (title, tags, profile, note), retryable upload queue to `/api/inbox`.
- **Entry Detail**: Native `AVPlayer` streaming (PC transcodes/caches MKV -> MP4 with HTTP Range seeking), metadata & tag editor, Markdown note editor, GPG passphrase unlock.
- **Stats**: Streaks, storage KPIs, Swift Charts activity bar chart, per-profile storage breakdown.
- **Settings & Pairing**: Scan `vj serve` QR code (`vj://pair?url=...&token=...`), Keychain-backed API token & GPG passphrase, Jalali/Gregorian preference, OSD style picker.

## Build (No Mac Required)
Push to GitHub — [`.github/workflows/build.yml`](.github/workflows/build.yml) runs on `macos-latest`, generates `vj.xcodeproj` via XcodeGen, builds an unsigned Release `.app`, and uploads `vj-unsigned.ipa` as a workflow artifact.

Sideload `vj-unsigned.ipa` with AltStore, SideStore, Sideloadly, or TrollStore.

## Pair with `vj`
On your Linux PC:
```bash
vj serve --token your-secret-token
```
Scan the terminal QR code in **Settings -> Scan Pairing QR Code**.
