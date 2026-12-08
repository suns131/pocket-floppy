#!/bin/sh
# Builds PocketMedia.framework for the simulator and the device and wraps both into
# ios/Frameworks/PocketMedia.xcframework of the app. Needs ../ffmpeg/out/{sim,dev}.
set -eu
cd "$(dirname "$0")"
HERE=$PWD
FF=$HERE/../ffmpeg/out
APP=$HOME/APKNovel/ios
rm -rf out; mkdir -p out
for slice in sim dev; do
  case $slice in
    sim) sdk=iphonesimulator; target=arm64-apple-ios18.0-simulator ;;
    dev) sdk=iphoneos; target=arm64-apple-ios18.0 ;;
  esac
  fw=out/$slice/PocketMedia.framework
  mkdir -p "$fw"
  xcrun --sdk $sdk clang -target $target -fobjc-arc -O2 -fvisibility=hidden -dynamiclib \
    -install_name @rpath/PocketMedia.framework/PocketMedia \
    -I"$FF/$slice/include" pocketmedia.m "$FF/$slice/lib/libffmpeg.a" \
    -framework AVFoundation -framework CoreMedia -framework CoreVideo -framework AudioToolbox -framework VideoToolbox \
    -framework CoreFoundation -framework Foundation -framework Security -lz -lbz2 -liconv \
    -Wl,-exported_symbol,_pocket_media_convert -Wl,-exported_symbol,_pocket_media_cancel -Wl,-exported_symbol,_pocket_media_describe \
    -Wl,-dead_strip -o "$fw/PocketMedia"
  xcrun strip -x "$fw/PocketMedia"
  cat > "$fw/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
<key>CFBundleExecutable</key><string>PocketMedia</string>
<key>CFBundleIdentifier</key><string>com.suns.apknovel.PocketMedia</string>
<key>CFBundleInfoDictionaryVersion</key><string>6.0</string>
<key>CFBundleName</key><string>PocketMedia</string>
<key>CFBundlePackageType</key><string>FMWK</string>
<key>CFBundleShortVersionString</key><string>1.0</string>
<key>CFBundleVersion</key><string>1</string>
<key>MinimumOSVersion</key><string>18.0</string>
<key>CFBundleSupportedPlatforms</key><array><string>$( [ $slice = sim ] && echo iPhoneSimulator || echo iPhoneOS )</string></array>
</dict></plist>
PLIST
done
rm -rf "$APP/Frameworks/PocketMedia.xcframework"
xcodebuild -create-xcframework -framework out/sim/PocketMedia.framework -framework out/dev/PocketMedia.framework \
  -output "$APP/Frameworks/PocketMedia.xcframework" >/dev/null
echo "PocketMedia.xcframework written"
