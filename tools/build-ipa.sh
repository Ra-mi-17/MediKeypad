#!/usr/bin/env bash
# 端末用の IPA を作る（Mac 用）。Apple の証明書では署名しないので、AltStore などで入れるときに各自の Apple ID で署名される
set -euo pipefail
cd "$(dirname "$0")/.."
[ -f shared/dict/medikeypad.dic ] || gunzip -k shared/dict/medikeypad.dic.gz
(cd ios && xcodegen)
xcodebuild build -project ios/MediKeypad.xcodeproj -scheme MediKeypad -configuration Release -sdk iphoneos -destination 'generic/platform=iOS' -derivedDataPath out/ipa CODE_SIGNING_ALLOWED=NO ${MK_VERSION_NAME:+MARKETING_VERSION=$MK_VERSION_NAME} ${MK_VERSION_CODE:+CURRENT_PROJECT_VERSION=$MK_VERSION_CODE} > out-ipa.log 2>&1 || { grep -E "error:|\*\*" out-ipa.log; exit 1; }
APP=out/ipa/Build/Products/Release-iphoneos/MediKeypad.app
# 再署名するツールが App Group を認識できるように、権限情報だけを埋め込む（仮の署名）
codesign -f -s - --entitlements ios/Keyboard/Keyboard.entitlements "$APP/PlugIns/MediKeypadKeyboard.appex"
codesign -f -s - --entitlements ios/App/App.entitlements "$APP"
rm -rf out/Payload out/MediKeypad.ipa; mkdir -p out/Payload; cp -R "$APP" out/Payload/
(cd out && zip -qry MediKeypad.ipa Payload); ls -l out/MediKeypad.ipa
