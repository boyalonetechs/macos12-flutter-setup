# macOS 12 Flutter Setup (Intel)

One-shot setup script for a Flutter dev environment on **macOS 12.7 Monterey (Intel/x64)**. It installs the newest tool versions that actually run on Monterey and wires them together (PATH, ownership, doctor checks).

## What it installs

- **Flutter 3.38.10** (stable, x64) + Dart 3.10.9 — *Flutter 3.47.x requires macOS 14+, so 3.38.10 is the newest that runs on macOS 12*
- **VS Code** (universal) + Dart/Flutter extensions
- **Microsoft OpenJDK 17**
- **Android SDK** (no Android Studio): cmdline-tools, platform-tools, emulator, build-tools 35/36, platforms 35/36, `android-36;google_apis;x86_64` system image
- **AVD** `pixel_6_api36` with a device skin
- **CocoaPods** (user gem) with Ruby 2.6-compatible pins (`ffi`, `zeitwerk`, `i18n`, `activesupport`)
- **Brave 1.92.144** as `CHROME_EXECUTABLE` — *Brave 1.93+ dropped macOS 12; 1.92.144 is the last supported build*

It also configures `~/.zshrc` (PATH / `JAVA_HOME` / `ANDROID_HOME` / `CHROME_EXECUTABLE`) and fixes ownership of tool dirs under `$HOME`.

## Usage

```bash
chmod +x setup-macos12-flutter.sh
./setup-macos12-flutter.sh
```

Then open a new terminal (or `source ~/.zshrc`) and run `flutter doctor`.

## Notes

- **Xcode 14.2** is the maximum for Monterey (Skylake Macs can't go to Ventura). If Xcode isn't installed, download `Xcode_14.2.xip` from Apple Developer, place it in `/Applications` or `~/Downloads`, and re-run the script (it auto-expands it). Then:
  ```bash
  sudo xcode-select -s /Applications/Xcode.app/Contents/Developer
  sudo xcodebuild -license accept
  sudo xcodebuild -runFirstLaunch
  ```
- `flutter doctor` will warn "Xcode 15 recommended" — harmless on this machine; iOS builds work on 14.2.
- The script is idempotent and retries flaky downloads (`curl -C -` resume).
- Android emulator (first cold boot is slow on this CPU): `~/Library/Android/sdk/emulator/emulator -avd pixel_6_api36`
- iOS simulator: `open -a Simulator`

## Target machine

Tested against: macOS 12.7.6 (21H1320), Intel i5-6300U, x86_64.
