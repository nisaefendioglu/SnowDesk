#!/bin/bash
# Kullanım: ./build.sh        → derler
#           ./build.sh run    → derler ve çalıştırır
set -euo pipefail
cd "$(dirname "$0")"

APP="build/YilbasiKar.app"
ARCH="$(uname -m)"

rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp Info.plist "$APP/Contents/Info.plist"

swiftc -O -parse-as-library -swift-version 5 \
  -target "${ARCH}-apple-macos14.0" \
  -framework AppKit -framework QuartzCore -framework ScreenCaptureKit -framework AVFoundation -framework CoreMedia -framework Carbon \
  -o "$APP/Contents/MacOS/YilbasiKar" \
  Sources/*.swift

# Geliştirici sertifikası varsa onunla imzala: macOS izinleri yeniden derlemede kaybolmasın.
IDENT="$(security find-identity -v -p codesigning 2>/dev/null | grep -m1 -E '"(Apple Development|Developer ID Application)' | sed -E 's/.*"(.*)".*/\1/' || true)"
if [[ -n "$IDENT" ]] && codesign --force --sign "$IDENT" "$APP" >/dev/null 2>&1; then
  echo "🔏 İmza: $IDENT"
else
  codesign --force --sign - "$APP" >/dev/null 2>&1 || true
  echo "🔏 İmza: ad-hoc"
fi
echo "✅ Derlendi: $APP"

if [[ "${1:-}" == "run" ]]; then
  pkill -x YilbasiKar 2>/dev/null || true
  sleep 0.3
  # ~/Applications altına kopyala: Spotlight'tan da açılabilsin.
  mkdir -p "$HOME/Applications"
  rm -rf "$HOME/Applications/YilbasiKar.app"
  cp -R "$APP" "$HOME/Applications/YilbasiKar.app"
  open "$HOME/Applications/YilbasiKar.app"
  echo "❄️  Çalışıyor — menü çubuğundaki kar tanesinden yönetebilirsin."
fi
