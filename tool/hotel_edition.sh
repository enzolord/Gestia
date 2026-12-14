#!/usr/bin/env bash
# Prépare une copie de travail pour compiler Gestia Hôtel, application
# distincte de Gestia Restaurant : identifiant, nom, nom du binaire et
# icônes (G bleu nuit) propres à l'hôtel.
# Nom macOS en ASCII (« Gestia Hotel ») : la signature ad hoc échoue sur un
# nom de binaire accentué. À lancer en CI avant
# `flutter build ... -t lib/main_hotel.dart` ; ne pas committer le résultat.
# Les icônes sont pré-rendues dans assets/branding/hotel/icons.
set -euo pipefail
cd "$(dirname "$0")/.."
I=assets/branding/hotel/icons
# sed -i portable (GNU et BSD/macOS).
sub() { sed -i.bak "$1" "$2" && rm -f "$2.bak"; }

# Android : identifiant et nom affiché (le namespace Kotlin ne change pas).
sub 's/applicationId = "cm.gestia.gestia"/applicationId = "cm.gestia.hotel"/' android/app/build.gradle.kts
sub 's/android:label="Gestia"/android:label="Gestia Hôtel"/' android/app/src/main/AndroidManifest.xml
for d in mdpi hdpi xhdpi xxhdpi xxxhdpi; do
  cp "$I/android/ic_launcher-$d.png" "android/app/src/main/res/mipmap-$d/ic_launcher.png"
done

# macOS
sub 's/^PRODUCT_NAME = .*/PRODUCT_NAME = Gestia Hotel/' macos/Runner/Configs/AppInfo.xcconfig
sub 's/^PRODUCT_BUNDLE_IDENTIFIER = .*/PRODUCT_BUNDLE_IDENTIFIER = cm.gestia.hotel/' macos/Runner/Configs/AppInfo.xcconfig
cp "$I"/macos/*.png macos/Runner/Assets.xcassets/AppIcon.appiconset/

# Windows
sub 's/set(BINARY_NAME "gestia")/set(BINARY_NAME "gestia_hotel")/' windows/CMakeLists.txt
sub 's/L"Gestia"/L"Gestia H\\u00f4tel"/' windows/runner/main.cpp
sub 's/"gestia" "\\0"/"gestia_hotel" "\\0"/; s/"gestia.exe" "\\0"/"gestia_hotel.exe" "\\0"/' windows/runner/Runner.rc
cp "$I/app_icon.ico" windows/runner/resources/app_icon.ico

# Linux
sub 's/set(BINARY_NAME "gestia")/set(BINARY_NAME "gestia_hotel")/; s/set(APPLICATION_ID "cm.gestia.gestia")/set(APPLICATION_ID "cm.gestia.hotel")/' linux/CMakeLists.txt
sub 's/"Gestia")/"Gestia Hôtel")/' linux/runner/my_application.cc

# Web
sub 's/"Gestia"/"Gestia Hôtel"/g' web/manifest.json
sub 's#<title>Gestia</title>#<title>Gestia Hôtel</title>#' web/index.html
cp "$I/web/favicon.png" web/favicon.png
for f in Icon-192 Icon-512 Icon-maskable-192 Icon-maskable-512; do
  cp "$I/web/$f.png" "web/icons/$f.png"
done

# iOS (projet généré en CI, s'il existe)
if [ -d ios/Runner ]; then
  sub 's/PRODUCT_BUNDLE_IDENTIFIER = cm.gestia.gestia;/PRODUCT_BUNDLE_IDENTIFIER = cm.gestia.hotel;/' ios/Runner.xcodeproj/project.pbxproj
  /usr/libexec/PlistBuddy -c "Set :CFBundleDisplayName Gestia Hôtel" ios/Runner/Info.plist
  cp "$I/ios-1024.png" ios/Runner/Assets.xcassets/AppIcon.appiconset/Icon-1024.png
fi
echo "Copie de travail prête pour Gestia Hôtel."
