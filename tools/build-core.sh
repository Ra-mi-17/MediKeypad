#!/usr/bin/env bash
# 変換エンジンを手元でビルドする: tools/build-core.sh <出力フォルダ> [追加フラグ]
# CXX で C++ コンパイラを指定できる（既定は c++）。変更のあったファイルだけを並列にコンパイルする。
set -euo pipefail
cd "$(dirname "$0")/.."
OUT=$1; shift || true
CXX=${CXX:-c++}; mkdir -p "$OUT"
pids=()
for f in shared/core/*.cpp shared/test/*.cpp; do
  o="$OUT/$(basename "$f" .cpp).o"
  if [ ! -f "$o" ] || [ -n "$(find shared/core shared/test \( -name '*.h' -o -path "$f" \) -newer "$o" -print -quit)" ]; then
    $CXX -std=c++17 -O2 -Wall -Wextra -Wno-nullability-completeness "$@" -c "$f" -o "$o" & pids+=($!)
  fi
done
for p in "${pids[@]:-}"; do [ -z "$p" ] || wait "$p"; done
CORE="$OUT/dictionary.o $OUT/kana.o $OUT/lattice.o $OUT/engine.o"
for t in shared/test/*.cpp; do n=$(basename "$t" .cpp); $CXX "$@" $CORE "$OUT/$n.o" -o "$OUT/$n.exe" & done
wait
