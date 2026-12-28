#!/bin/bash
# Builds an unsigned Skein.ipa on Linux.
# TOOLCHAIN: github.com/kabiroberai/swift-toolchain-linux v2.3.0 (linux/iphone)
# SDK: iPhoneOS16.5.sdk
set -euo pipefail
cd "$(dirname "$0")"
: "${TOOLCHAIN:?}" "${SDK:?}"
export PATH="$TOOLCHAIN/bin:$PATH"
OUT=${OUT:-build}; APP=$OUT/Payload/Skein.app; EXT=$APP/PlugIns/SkeinLive.appex
rm -rf "$OUT/Payload" "$OUT/Skein.ipa"; mkdir -p "$EXT" "$OUT/cache"
FLAGS=(-target arm64-apple-ios16.2 -sdk "$SDK" -O -wmo -swift-version 5 -parse-as-library -resource-dir "$TOOLCHAIN/lib/swift" -module-cache-path "$OUT/cache"
  -Xlinker -dead_strip)
swiftc "${FLAGS[@]}" -module-name Skein Shared/*.swift App/*.swift -o "$APP/Skein" & A=$!
swiftc "${FLAGS[@]}" -module-name SkeinLive -application-extension Shared/*.swift LiveActivity/*.swift \
  -Xlinker -e -Xlinker _NSExtensionMain -o "$EXT/SkeinLive" & B=$!
wait $A; wait $B
strip -x "$APP/Skein" "$EXT/SkeinLive"
cp Resources/App-Info.plist "$APP/Info.plist"
cp Resources/Live-Info.plist "$EXT/Info.plist"
cp Resources/*.png Resources/PrivacyInfo.xcprivacy "$APP/"
printf 'APPL????' > "$APP/PkgInfo"
chmod 755 "$APP/Skein" "$EXT/SkeinLive"
(cd "$OUT" && zip -qr -X Skein.ipa Payload)
echo "$OUT/Skein.ipa"
