#!/bin/zsh
# Builds and signs build/MacBar.app. With --install, also replaces the copy in /Applications and opens it.
# The signature has to stay the same between builds: macOS ties the permissions to it.
set -euo pipefail
cd "${0:A:h}/.."

readonly identity="MacBar Local Signing"
readonly bundle_id="local.humanchan.macbar"
readonly app=build/MacBar.app
readonly installed=/Applications/MacBar.app

# UITESTING=1 adds a way for scripts to open the panel. Never leave such a build installed.
flags=()
if [[ -n "${UITESTING:-}" ]]; then flags=(-Xswiftc -DUITESTING --scratch-path .build/uitesting); fi
swift build -c release --product MacBar "${flags[@]}"
products="$(swift build -c release --product MacBar "${flags[@]}" --show-bin-path)"

rm -rf "$app"
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources"
cp "$products/MacBar" "$app/Contents/MacOS/MacBar"
cp LICENSES/Cheeks-Apache-2.0.txt "$app/Contents/Resources/"
cat > "$app/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>CFBundleIdentifier</key><string>$bundle_id</string>
  <key>CFBundleName</key><string>MacBar</string>
  <key>CFBundleExecutable</key><string>MacBar</string>
  <key>CFBundlePackageType</key><string>APPL</string>
  <key>CFBundleInfoDictionaryVersion</key><string>6.0</string>
  <key>CFBundleShortVersionString</key><string>1.0</string>
  <key>CFBundleVersion</key><string>1</string>
  <key>CFBundleDevelopmentRegion</key><string>zh-Hans</string>
  <key>CFBundleLocalizations</key><array><string>zh-Hans</string></array>
  <key>LSMinimumSystemVersion</key><string>27.0</string>
  <key>LSMultipleInstancesProhibited</key><true/>
  <key>LSUIElement</key><true/>
  <key>NSHighResolutionCapable</key><true/>
</dict>
</plist>
PLIST
plutil -lint -s "$app/Contents/Info.plist"
codesign --force --options runtime --timestamp=none --sign "$identity" "$app"
codesign --verify --strict "$app"
echo "Built $app"

[[ "${1:-}" == --install ]] || exit 0

readonly staged=/Applications/.MacBar-new.app
readonly previous=/Applications/.MacBar-old.app

if [[ -e "$installed" ]]; then
  found="$(defaults read "$installed/Contents/Info" CFBundleIdentifier)"
  [[ "$found" == "$bundle_id" ]] || { echo "$installed is a different app ($found). Nothing was replaced." >&2; exit 1 }
fi

is_running() { pgrep -f "^$installed/Contents/MacOS/MacBar" >/dev/null }
if is_running; then
  # Quitting properly puts every icon back in the menu bar first.
  osascript -e "tell application id \"$bundle_id\" to quit" >/dev/null || true
  for _ in {1..40}; do is_running || break; sleep 0.25; done
  if is_running; then echo "MacBar is still running. Quit it and try again. Nothing was replaced." >&2; exit 1; fi
fi

# The old copy goes only once the new one is in place.
rm -rf "$staged" "$previous"
ditto "$app" "$staged"
codesign --verify --strict "$staged"
if [[ -e "$installed" ]]; then mv "$installed" "$previous"; fi
mv "$staged" "$installed" || { [[ ! -e "$previous" ]] || mv "$previous" "$installed"; exit 1 }
rm -rf "$previous"
open "$installed"
echo "Installed and opened $installed"
