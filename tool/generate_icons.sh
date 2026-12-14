#!/usr/bin/env bash
# Régénère les icônes de toutes les plateformes à partir des PNG maîtres
# assets/branding/logo-1024.png (coins arrondis) et logo-square-1024.png
# (plein cadre, pour iOS et l'icône web « maskable »).
# Les PNG maîtres sont rendus depuis les SVG du même dossier.
# Prérequis : ImageMagick (convert).
set -euo pipefail
cd "$(dirname "$0")/.."
B=assets/branding
R=$B/logo-1024.png
S=$B/logo-square-1024.png
png() { convert "$1" -filter Lanczos -resize "$2x$2" -strip "$3"; }

# Logo dans l'application
png "$R" 256 "$B/logo.png"

# Android
for d in mdpi:48 hdpi:72 xhdpi:96 xxhdpi:144 xxxhdpi:192; do
  png "$R" "${d#*:}" "android/app/src/main/res/mipmap-${d%%:*}/ic_launcher.png"
done

# macOS
for s in 16 32 64 128 256 512 1024; do
  png "$R" "$s" "macos/Runner/Assets.xcassets/AppIcon.appiconset/app_icon_$s.png"
done

# Windows
convert "$R" -define icon:auto-resize=256,128,64,48,32,16 windows/runner/resources/app_icon.ico

# Web
png "$R" 32 web/favicon.png
png "$R" 192 web/icons/Icon-192.png
png "$R" 512 web/icons/Icon-512.png
png "$S" 192 web/icons/Icon-maskable-192.png
png "$S" 512 web/icons/Icon-maskable-512.png

# iOS (dossier généré en CI) : une seule image 1024 plein cadre, sans transparence
if [ -d ios/Runner/Assets.xcassets/AppIcon.appiconset ]; then
  dir=ios/Runner/Assets.xcassets/AppIcon.appiconset
  rm -f "$dir"/*.png
  convert "$S" -background '#1F7A4D' -alpha remove -alpha off -strip "$dir/Icon-1024.png"
  cat > "$dir/Contents.json" <<'JSON'
{"images":[{"filename":"Icon-1024.png","idiom":"universal","platform":"ios","size":"1024x1024"}],"info":{"author":"xcode","version":1}}
JSON
fi
