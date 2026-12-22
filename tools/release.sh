#!/usr/bin/env bash
# リリースを作る: tools/release.sh 1.0.0
# APK は手元の署名鍵（signing/、Git管理外）で署名し、IPA は GitHub Actions が作ったものを使う
set -euo pipefail
cd "$(dirname "$0")/.."
V=$1; IFS=. read -r a b c <<< "$V"; CODE=$((a * 10000 + b * 100 + c))
[ -f signing/keystore.properties ] || { echo "signing/ に署名鍵がありません（別の鍵で署名すると、入れ済みのアプリを更新できなくなります）"; exit 1; }
[ -z "$(git status --porcelain)" ] || { echo "コミットしていない変更があります"; exit 1; }
SHA=$(git rev-parse HEAD); RUN=$(gh run list --workflow build.yml --commit "$SHA" --status success -L 1 --json databaseId -q '.[0].databaseId')
[ -n "$RUN" ] || { echo "このコミットの自動試験がまだ通っていません"; exit 1; }
OUT=out/release; rm -rf "$OUT"; mkdir -p "$OUT"
(cd android && MK_VERSION_NAME=$V MK_VERSION_CODE=$CODE ./gradlew :app:assembleRelease --console=plain -q)
cp android/app/build/outputs/apk/release/app-release.apk "$OUT/MediKeypad-Android.apk"
gh run download "$RUN" -n ios-ipa -D "$OUT"; mv "$OUT/MediKeypad.ipa" "$OUT/MediKeypad-iOS.ipa"
(cd "$OUT" && sha256sum *.apk *.ipa > SHA256SUMS.txt)
gh release create "v$V" "$OUT"/* --target "$SHA" --title "MediKeypad $V" --notes-file "${2:-docs/release-notes.md}"
