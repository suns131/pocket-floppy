#!/bin/sh
# usage: mkfw.sh   wraps the EasyRPG core dylibs (simulator, device) as RPG2kCore.framework slices in the app
set -e
W=$HOME/Library/Developer/APKNovel-work/easyrpg
OUT=$HOME/APKNovel/ios/Frameworks/RPG2kCore.xcframework
for pair in "sim:ios-arm64-simulator:iPhoneSimulator" "dev:ios-arm64:iPhoneOS"; do
  n=${pair%%:*}; rest=${pair#*:}; slice=${rest%%:*}; platform=${rest#*:}
  src=$W/out/$n/RPG2kCore
  [ -f "$src" ] || { echo "no $n build yet"; continue; }
  fw=$OUT/$slice/RPG2kCore.framework
  rm -rf "$fw"; mkdir -p "$fw"
  cp "$src" "$fw/RPG2kCore"
  strip -x "$fw/RPG2kCore" 2>/dev/null || true
  cat > "$fw/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>CFBundleExecutable</key><string>RPG2kCore</string>
  <key>CFBundleIdentifier</key><string>com.suns.apknovel.rpg2kcore</string>
  <key>CFBundleName</key><string>RPG2kCore</string>
  <key>CFBundlePackageType</key><string>FMWK</string>
  <key>CFBundleShortVersionString</key><string>0.8.1</string>
  <key>CFBundleVersion</key><string>1</string>
  <key>CFBundleSupportedPlatforms</key><array><string>$platform</string></array>
  <key>MinimumOSVersion</key><string>18.0</string>
</dict>
</plist>
PLIST
  echo "$slice: $(du -h "$fw/RPG2kCore" | cut -f1)"
done
