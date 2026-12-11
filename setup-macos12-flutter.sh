#!/usr/bin/env bash
set -euo pipefail

# One-shot setup for Flutter dev on macOS 12.7 Monterey (Intel x64).
# Installs: Xcode CLT check, Xcode.app (from local .xip if present), VS Code,
# Flutter 3.38.10, Microsoft OpenJDK 17, Android SDK (no Android Studio) + AVD,
# CocoaPods (Ruby 2.6-compatible pins), Brave 1.92.144 as CHROME_EXECUTABLE.
#
# Tuned for: macOS 12.7.6 Monterey, Intel (i5-6300U / Skylake). 
# Notes:
# - Flutter 3.47.x+ requires macOS 14; 3.38.10 is the newest that runs on macOS 12.
# - Xcode 14.2 is the max for Monterey. Xcode 15+ needs Ventura+.
# - Brave 1.93+ dropped macOS 12; 1.92.144 is the last supported build.

# ---------- config (macOS 12 / Intel) ----------
TARGET_USER="${SUDO_USER:-$USER}"
TARGET_HOME="$(eval echo "~$TARGET_USER")"
SDK_ROOT="$TARGET_HOME/Library/Android/sdk"
JDK_VER="17.0.20.1+1"
JDK_DIR="$TARGET_HOME/Library/Java/jdk-${JDK_VER}/Contents/Home"
JDK_TGZ="microsoft-jdk-17.0.20.1-macos-x64.tar.gz"
JDK_URL="https://aka.ms/download-jdk/${JDK_TGZ}"
FLUTTER_VER="3.38.10"
FLUTTER_URL="https://storage.googleapis.com/flutter_infra_release/releases/stable/macos/flutter_macos_${FLUTTER_VER}-stable.zip"
FLUTTER_SHA="b7056ba00082b9b814415e7516287bb94633c1108838bfe10f8f665307b99afa"
VSCODE_URL="https://update.code.visualstudio.com/1.141.0/darwin-universal/stable"
CMDLINE_ZIP="commandlinetools-mac-11076708_latest.zip"
CMDLINE_URL="https://dl.google.com/android/repository/${CMDLINE_ZIP}"
BRAVE_URL="https://github.com/brave/brave-browser/releases/download/v1.92.144/Brave-Browser-x64.dmg"
TMP="${TMPDIR:-/tmp}/flutter-setup-$$"
mkdir -p "$TMP"

log()  { printf '\n\033[1;32m==> %s\033[0m\n' "$*"; }
warn() { printf '\n\033[1;33m[warn] %s\033[0m\n' "$*"; }
die()  { printf '\n\033[1;31m[error] %s\033[0m\n' "$*" >&2; exit 1; }
as_user() { if [ "$(id -un)" = "$TARGET_USER" ]; then bash -lc "$1"; else sudo -u "$TARGET_USER" bash -lc "$1"; fi; }

retry() { # retry <tries> <sleep> <cmd...>
  local n=$1 s=$2; shift 2; local i=1
  until "$@"; do
    [ "$i" -ge "$n" ] && return 1
    warn "attempt $i/$n failed, retrying in ${s}s..."
    sleep "$s"; i=$((i+1))
  done
}

dl() { # dl <url> <out>
  local url="$1" out="$2"
  if [ -s "$out" ]; then log "already downloaded: $(basename "$out")"; return 0; fi
  log "downloading $(basename "$out")"
  retry 20 10 curl -fL -C - --retry 5 --retry-all-errors --retry-delay 5 \
    --connect-timeout 20 --speed-limit 1000 --speed-time 60 -o "$out" "$url"
}

need_sudo() {
  if [ "$(id -u)" -eq 0 ]; then return 0; fi
  sudo -v || die "sudo access is required (Xcode/Applications/ownership fixes)."
  # keep sudo alive
  while true; do sudo -n true; sleep 60; kill -0 "$$" || exit; done 2>/dev/null &
}

log "Target user: $TARGET_USER  home: $TARGET_HOME"
[ "$(uname -s)" = "Darwin" ] || die "This script is for macOS."
[ "$(uname -m)" = "x86_64" ] || warn "This script is tuned for Intel x64; arch=$(uname -m)."
sw_vers

need_sudo

# ---------- Xcode Command Line Tools ----------
if xcode-select -p >/dev/null 2>&1; then
  log "Xcode Command Line Tools already installed: $(xcode-select -p)"
else
  warn "Xcode Command Line Tools not found. Triggering installer (GUI prompt)..."
  xcode-select --install || true
  echo "Complete the Command Line Tools installer, then re-run this script."
  exit 0
fi

# ---------- Xcode.app (14.2 max for Monterey) ----------
if [ -d "/Applications/Xcode.app" ]; then
  log "Xcode.app present: $(/usr/bin/xcodebuild -version 2>/dev/null | head -1 || echo unknown)"
  sudo xcode-select -s /Applications/Xcode.app/Contents/Developer
  sudo xcodebuild -license accept 2>/dev/null || warn "If license not accepted, run: sudo xcodebuild -license accept"
  sudo xcodebuild -runFirstLaunch 2>/dev/null || true
else
  XIP="$(ls /Applications/Xcode*.xip "$TARGET_HOME"/Downloads/Xcode*.xip 2>/dev/null | head -1 || true)"
  if [ -n "$XIP" ]; then
    log "Expanding $XIP (this takes a while)..."
    (cd /Applications && sudo xip --expand "$XIP")
    if [ -d "/Applications/Xcode.app" ]; then
      sudo xcode-select -s /Applications/Xcode.app/Contents/Developer
      sudo xcodebuild -license accept || true
      sudo xcodebuild -runFirstLaunch || true
    fi
  else
    warn "Xcode.app not found. Download Xcode 14.2 (last for Monterey) from Apple Developer, place Xcode_14.2.xip in /Applications or ~/Downloads, then re-run. iOS builds need it."
  fi
fi

# ---------- VS Code ----------
if [ -d "/Applications/Visual Studio Code.app" ]; then
  log "VS Code already installed"
else
  dl "$VSCODE_URL" "$TMP/VSCode-darwin-universal.zip"
  log "Installing VS Code"
  rm -rf "$TMP/VSCode.app" "$TMP/Visual Studio Code.app"
  unzip -oq "$TMP/VSCode-darwin-universal.zip" -d "$TMP"
  sudo ditto "$TMP/Visual Studio Code.app" "/Applications/Visual Studio Code.app"
  sudo chown -R "$TARGET_USER":staff "/Applications/Visual Studio Code.app" 2>/dev/null || true
fi
# VS Code CLI + extensions
if [ -x "/Applications/Visual Studio Code.app/Contents/Resources/app/bin/code" ]; then
  CODECLI="/Applications/Visual Studio Code.app/Contents/Resources/app/bin/code"
  as_user "'$CODECLI' --install-extension Dart-Code.dart-code --force || true"
  as_user "'$CODECLI' --install-extension Dart-Code.flutter --force || true"
fi

# ---------- Brave (last macOS 12-compatible: 1.92.144) ----------
BRAVE_APP="/Applications/Brave Browser.app"
BRAVE_OK=0
if [ -d "$BRAVE_APP" ]; then
  BV="$("$BRAVE_APP/Contents/MacOS/Brave Browser" --version 2>/dev/null || true)"
  echo "$BV" | grep -q "150.1.92.144" && BRAVE_OK=1 || warn "Brave present but not the macOS-12 build ($BV); replacing with 1.92.144."
fi
if [ "$BRAVE_OK" -ne 1 ]; then
  dl "$BRAVE_URL" "$TMP/Brave-Browser-x64.dmg"
  pkill -x "Brave Browser" 2>/dev/null || true; sleep 1
  MNT=$(hdiutil attach -nobrowse -readonly "$TMP/Brave-Browser-x64.dmg" | awk '/\/Volumes\//{print substr($0,index($0,"/Volumes/"))}' | tail -1)
  sudo rm -rf "$BRAVE_APP"
  sudo cp -R "$MNT/Brave Browser.app" /Applications/
  hdiutil detach "$MNT" >/dev/null || true
  sudo xattr -dr com.apple.quarantine "$BRAVE_APP" 2>/dev/null || true
  sudo chown -R "$TARGET_USER":staff "$BRAVE_APP" 2>/dev/null || true
fi
"$BRAVE_APP/Contents/MacOS/Brave Browser" --version 2>/dev/null || warn "Brave version check failed (may still be fine in GUI)."

# ---------- Flutter 3.38.10 (newest that runs on macOS 12) ----------
FLUTTER_DIR="$TARGET_HOME/flutter"
if [ -x "$FLUTTER_DIR/bin/flutter" ] && "$FLUTTER_DIR/bin/flutter" --version 2>/dev/null | grep -q "$FLUTTER_VER"; then
  log "Flutter $FLUTTER_VER already installed"
else
  dl "$FLUTTER_URL" "$TMP/flutter.zip"
  log "Verifying Flutter sha256"
  echo "${FLUTTER_SHA}  $TMP/flutter.zip" | shasum -a 256 -c -
  log "Extracting Flutter to $TARGET_HOME (this takes a minute)..."
  # remove broken/newer install that can't run on macOS 12
  if [ -d "$FLUTTER_DIR" ]; then
    rm -rf "$FLUTTER_DIR.pre-setup-backup"
    mv "$FLUTTER_DIR" "$FLUTTER_DIR.pre-setup-backup"
  fi
  unzip -oq "$TMP/flutter.zip" -d "$TARGET_HOME"
  sudo chown -R "$TARGET_USER":staff "$FLUTTER_DIR"
fi

# ---------- JDK 17 (Microsoft) ----------
if [ -x "$JDK_DIR/bin/java" ]; then
  log "JDK already installed: $JDK_DIR"
else
  dl "$JDK_URL" "$TMP/$JDK_TGZ"
  mkdir -p "$TARGET_HOME/Library/Java"
  tar -xzf "$TMP/$JDK_TGZ" -C "$TARGET_HOME/Library/Java"
  ln -sfn "$TARGET_HOME/Library/Java/jdk-${JDK_VER}" "$TARGET_HOME/Library/Java/jdk-17"
  sudo chown -R "$TARGET_USER":staff "$TARGET_HOME/Library/Java"
fi

# ---------- Android SDK (no Android Studio) ----------
mkdir -p "$SDK_ROOT/cmdline-tools"
if [ ! -x "$SDK_ROOT/cmdline-tools/latest/bin/sdkmanager" ]; then
  dl "$CMDLINE_URL" "$TMP/$CMDLINE_ZIP"
  rm -rf "$TMP/cmdline-tools"
  unzip -oq "$TMP/$CMDLINE_ZIP" -d "$TMP"
  rm -rf "$SDK_ROOT/cmdline-tools/latest"
  mv "$TMP/cmdline-tools" "$SDK_ROOT/cmdline-tools/latest"
fi

export ANDROID_HOME="$SDK_ROOT"
export ANDROID_SDK_ROOT="$SDK_ROOT"
export JAVA_HOME="$JDK_DIR"
export PATH="$FLUTTER_DIR/bin:$JAVA_HOME/bin:$SDK_ROOT/cmdline-tools/latest/bin:$SDK_ROOT/platform-tools:$SDK_ROOT/emulator:$PATH"

log "Accepting Android licenses"
set +o pipefail
yes | sdkmanager --sdk_root="$SDK_ROOT" --licenses >/dev/null 2>&1 || true
set -o pipefail

log "Installing Android SDK packages (emulator, platform-tools, build-tools, platforms, system image)"
retry 5 15 sdkmanager --sdk_root="$SDK_ROOT" \
  "platform-tools" \
  "emulator" \
  "build-tools;35.0.0" \
  "build-tools;36.0.0" \
  "platforms;android-35" \
  "platforms;android-36" \
  "system-images;android-36;google_apis;x86_64"

# AVD
if [ ! -d "$TARGET_HOME/.android/avd/pixel_6_api36.avd" ]; then
  log "Creating AVD pixel_6_api36"
  mkdir -p "$TARGET_HOME/.android/avd"
  echo "no" | avdmanager create avd -n pixel_6_api36 -k "system-images;android-36;google_apis;x86_64" -d pixel_6 --force
fi
# add a proper skin (frame) for the AVD
SKIN_DIR="$SDK_ROOT/emulator/skins/pixel_6"
mkdir -p "$SKIN_DIR"
cat > "$SKIN_DIR/layout" <<'LAYOUT'
parts {
    portrait  { background { image   background_port.png } }
    landscape { background { image   background_land.png } }
    device    { display { width 1080 height 2400 x 0 y 0 } }
}
layouts {
    portrait {
        width 1136 height 2456 color 0x0d0e11 event EV_SW:0:1
        part1 { name portrait  x 0   y 0 }
        part2 { name landscape x 3000 y 0 }
        part3 { name device    x 28  y 28 }
    }
    landscape {
        width 2456 height 1136 color 0x0d0e11 event EV_SW:0:0
        dpad-rotation 3
        part1 { name portrait  x 3000 y 0 }
        part2 { name landscape x 0    y 0 }
        part3 { name device    x 28   y 1108 rotation 3 }
    }
}
keyboard { charmap qwerty2 }
network { speed full delay none }
LAYOUT
# generate simple bezel PNGs with system ruby (present on macOS 12)
/usr/bin/ruby - "$SKIN_DIR" <<'RUBY'
require 'zlib'
skin = ARGV[0]
def png(path,w,h,rows)
  raw=""; rows.each{|r| raw << "\x00" << r}
  idat = Zlib::Deflate.deflate(raw,9)
  chunk = ->(t,d){ [d.bytesize].pack('N')+t+d+[Zlib.crc32(t+d)].pack('N') }
  File.binwrite(path, "\x89PNG\r\n\x1a\n".b + chunk.call('IHDR',[w,h,8,6,0,0,0].pack('NNC5')) + chunk.call('IDAT',idat) + chunk.call('IEND',''))
end
def bezel(w,h,bz,r)
  body=[13,14,17,255].pack('C4'); rec=[0,0,0,255].pack('C4'); clr=[0,0,0,0].pack('C4')
  (0...h).map do |y|
    cy = y<r ? y : (y>=h-r ? h-1-y : nil)
    x0 = cy ? (r - Math.sqrt(r*r-(r-cy)*(r-cy))).ceil : 0
    inner = (y>=bz && y<h-bz) ? (body*bz + rec*(w-2*bz) + body*bz) : (body*w)
    (clr*x0) + inner.byteslice(x0*4, (w-2*x0)*4) + (clr*x0)
  end
end
png("#{skin}/background_port.png",1136,2456,bezel(1136,2456,28,64))
png("#{skin}/background_land.png",2456,1136,bezel(2456,1136,28,64))
RUBY
AVD_CFG="$TARGET_HOME/.android/avd/pixel_6_api36.avd/config.ini"
if [ -f "$AVD_CFG" ]; then
  grep -q '^skin.name=' "$AVD_CFG" && sed -i '' 's/^skin.name=.*/skin.name=pixel_6/' "$AVD_CFG" || echo 'skin.name=pixel_6' >> "$AVD_CFG"
  grep -q '^skin.path=' "$AVD_CFG" && sed -i '' "s#^skin.path=.*#skin.path=$SKIN_DIR#" "$AVD_CFG" || echo "skin.path=$SKIN_DIR" >> "$AVD_CFG"
  grep -q '^hw.gpu.enabled=' "$AVD_CFG" && sed -i '' 's/^hw.gpu.enabled=.*/hw.gpu.enabled=yes/' "$AVD_CFG" || echo 'hw.gpu.enabled=yes' >> "$AVD_CFG"
  grep -q '^hw.gpu.mode=' "$AVD_CFG" && sed -i '' 's/^hw.gpu.mode=.*/hw.gpu.mode=host/' "$AVD_CFG" || echo 'hw.gpu.mode=host' >> "$AVD_CFG"
  grep -q '^showDeviceFrame=' "$AVD_CFG" && sed -i '' 's/^showDeviceFrame=.*/showDeviceFrame=yes/' "$AVD_CFG" || echo 'showDeviceFrame=yes' >> "$AVD_CFG"
fi

# ---------- CocoaPods (system Ruby 2.6 on macOS 12 needs pinned deps) ----------
if as_user "export PATH=\"$TARGET_HOME/.gem/ruby/2.6.0/bin:\$PATH\"; command -v pod >/dev/null 2>&1 && pod --version >/dev/null 2>&1"; then
  log "CocoaPods already installed"
else
  log "Installing CocoaPods (Ruby 2.6-compatible pins)"
  gem_install_user() { as_user "gem install '$1' -v '$2' --user-install --no-document"; }
  # pin order matters for Ruby 2.6 / RubyGems 3.0.x
  gem_install_user ffi 1.15.5
  gem_install_user zeitwerk 2.6.18
  gem_install_user i18n 1.14.8
  gem_install_user activesupport 6.1.7.10
  as_user "gem install cocoapods --user-install --no-document" || {
    warn "cocoapods gem hit a resolver conflict; retrying with conservative deps"
    gem_install_user ethon 0.16.0 || true
    as_user "gem install cocoapods -v 1.15.2 --user-install --no-document"
  }
fi

# ---------- shell config (idempotent) ----------
ZSHRC="$TARGET_HOME/.zshrc"
touch "$ZSHRC"
add_line() { grep -Fqs "$1" "$ZSHRC" || echo "$1" >> "$ZSHRC"; }
add_line 'export PATH="$HOME/flutter/bin:$PATH"'
add_line 'export ANDROID_HOME="$HOME/Library/Android/sdk"'
add_line 'export ANDROID_SDK_ROOT="$ANDROID_HOME"'
add_line 'export PATH="$ANDROID_HOME/cmdline-tools/latest/bin:$ANDROID_HOME/platform-tools:$ANDROID_HOME/emulator:$PATH"'
add_line 'export JAVA_HOME="$HOME/Library/Java/jdk-17/Contents/Home"'
add_line 'export PATH="$JAVA_HOME/bin:$PATH"'
add_line 'export CHROME_EXECUTABLE="/Applications/Brave Browser.app/Contents/MacOS/Brave Browser"'
add_line 'export PATH="$HOME/.gem/ruby/2.6.0/bin:$PATH"'

# ---------- ownership / permissions (fix root-owned files under $HOME) ----------
log "Fixing ownership under $TARGET_HOME (Flutter/Android/JDK/.android/.gem)"
sudo chown -R "$TARGET_USER":staff "$FLUTTER_DIR" "$TARGET_HOME/Library/Java" "$SDK_ROOT" "$TARGET_HOME/.android" "$TARGET_HOME/.gem" 2>/dev/null || true
sudo chown "$TARGET_USER":staff "$ZSHRC" 2>/dev/null || true

# ---------- verify ----------
log "Verification"
as_user "export PATH=\"$FLUTTER_DIR/bin:$JDK_DIR/bin:$SDK_ROOT/cmdline-tools/latest/bin:$SDK_ROOT/platform-tools:$SDK_ROOT/emulator:$TARGET_HOME/.gem/ruby/2.6.0/bin:\$PATH\"; \
  export ANDROID_HOME=\"$SDK_ROOT\"; export ANDROID_SDK_ROOT=\"$SDK_ROOT\"; export JAVA_HOME=\"$JDK_DIR\"; \
  export CHROME_EXECUTABLE=\"$BRAVE_APP/Contents/MacOS/Brave Browser\"; \
  flutter --version; echo '---'; java -version 2>&1 | head -1; echo '---'; pod --version 2>&1 | tail -1; echo '---'; adb --version 2>&1 | head -1; echo '---'; emulator -version 2>&1 | head -1"

log "Running flutter doctor (network-dependent checks may vary)"
as_user "export PATH=\"$FLUTTER_DIR/bin:$JDK_DIR/bin:$SDK_ROOT/cmdline-tools/latest/bin:$SDK_ROOT/platform-tools:$SDK_ROOT/emulator:$TARGET_HOME/.gem/ruby/2.6.0/bin:\$PATH\"; \
  export ANDROID_HOME=\"$SDK_ROOT\"; export ANDROID_SDK_ROOT=\"$SDK_ROOT\"; export JAVA_HOME=\"$JDK_DIR\"; \
  export CHROME_EXECUTABLE=\"$BRAVE_APP/Contents/MacOS/Brave Browser\"; \
  flutter doctor || true"

cat <<'NOTE'

Done (what this installed / configured)
- Flutter 3.38.10 (macOS 12-compatible) + Dart 3.10.9
- VS Code + Dart/Flutter extensions
- Microsoft OpenJDK 17
- Android SDK cmdline-tools, platform-tools, emulator, build-tools 35/36, platforms 35/36, android-36 google_apis x86_64 image
- AVD: pixel_6_api36 (with a device skin)
- CocoaPods (user gem, Ruby 2.6-compatible pins)
- Brave 1.92.144 set as CHROME_EXECUTABLE (last Brave build for macOS 12)
- ~/.zshrc PATH/JAVA_HOME/ANDROID_HOME/CHROME_EXECUTABLE configured

Manual / expected notes
- Xcode 14.2 is the max for Monterey (Skylake). If it wasn't in /Applications, download Xcode_14.2.xip from Apple Developer, place it in /Applications or ~/Downloads, re-run. Then: sudo xcode-select -s /Applications/Xcode.app/Contents/Developer && sudo xcodebuild -license accept && sudo xcodebuild -runFirstLaunch
- flutter doctor will warn "Xcode 15 recommended" — harmless on this Mac.
- Open a new terminal (or: source ~/.zshrc) before using flutter/pod/adb.
- Android emulator (cold boot is slow on this CPU; use quick boot after first run): 
    $HOME/Library/Android/sdk/emulator/emulator -avd pixel_6_api36
- iOS simulator: open -a Simulator

NOTE
