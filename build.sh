#!/bin/zsh
# Builds "build/Claude Usage.app". Pass --install to also install it in /Applications.
set -euo pipefail
cd "${0:A:h}"
app="build/Claude Usage.app"
rm -rf "$app"
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources"
if [[ ! -f Icon/AppIcon.icns || Icon/make-icon.swift -nt Icon/AppIcon.icns ]]; then
  rm -rf build/AppIcon.iconset
  swift Icon/make-icon.swift build/AppIcon.iconset
  iconutil -c icns build/AppIcon.iconset -o Icon/AppIcon.icns
fi
cp Icon/AppIcon.icns "$app/Contents/Resources/"
swiftc -O -swift-version 5 -target "$(uname -m)-apple-macosx14.0" \
  Sources/*.swift -o "$app/Contents/MacOS/ClaudeUsage"
cat > "$app/Contents/Info.plist" <<'P'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
  <key>CFBundleIdentifier</key><string>local.claude-usage</string>
  <key>CFBundleName</key><string>Claude Usage</string>
  <key>CFBundleExecutable</key><string>ClaudeUsage</string>
  <key>CFBundleIconFile</key><string>AppIcon</string>
  <key>CFBundlePackageType</key><string>APPL</string>
  <key>CFBundleShortVersionString</key><string>1.0</string>
  <key>CFBundleVersion</key><string>1</string>
  <key>LSMinimumSystemVersion</key><string>14.0</string>
  <key>LSUIElement</key><true/>
</dict></plist>
P
codesign --force --sign - "$app"
if [[ "${1:-}" == "--install" ]]; then
  target="/Applications/Claude Usage.app"
  if [[ -e "$target" ]]; then
    id=$(plutil -extract CFBundleIdentifier raw "$target/Contents/Info.plist" 2>/dev/null || true)
    if [[ "$id" != "local.claude-usage" ]]; then
      echo "$target is a different app, so it was not replaced." >&2
      exit 1
    fi
    rm -rf "$target"
  fi
  ditto "$app" "$target"
  echo "Installed to $target"
fi
