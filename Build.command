#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
if [[ -z "${DEVELOPER_DIR:-}" && -d /Applications/Xcode.app/Contents/Developer ]]; then
    export DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer
fi
if ! /usr/bin/xcodebuild -version >/dev/null 2>&1; then
    echo "Установите Xcode 16 или новее. Откройте его и завершите первую настройку."
    exit 1
fi
mkdir -p Build
/usr/bin/xcodebuild -project Forma.xcodeproj -scheme Forma -configuration Release \
    -destination 'platform=macOS' -derivedDataPath "$PWD/Build" \
    ARCHS=arm64 ONLY_ACTIVE_ARCH=YES CODE_SIGN_IDENTITY=- CODE_SIGN_STYLE=Manual build \
    2>&1 | /usr/bin/tee Build/build.log
app="$PWD/Build/Build/Products/Release/Forma.app"
/usr/bin/codesign --verify --deep --strict --verbose=2 "$app"
echo "Приложение собрано. Скопируйте Forma.app в «Программы» и откройте оттуда."
if [[ -z "${CI:-}" ]]; then /usr/bin/open -R "$app"; fi
