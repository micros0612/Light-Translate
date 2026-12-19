#!/bin/bash
# 传入一个全新的本机目录。只构建和跑离线检查，不安装或打开轻译。
set -euo pipefail
if [[ $# -ne 1 || -e "$1" || -L "$1" ]]; then
  echo '请传入一个尚不存在的输出目录。' >&2
  exit 2
fi
top="$(cd "$(dirname "$0")/.." && pwd -P)"
src="$top/Source"
mkdir -p "$1"
out="$(cd "$1" && pwd -P)"
bash "$src/build.sh" "$out"
export TMPDIR="$out/cache/tmp"
sdk="$(xcrun --sdk macosx --show-sdk-path)"
frontend="$(xcrun --sdk macosx --find swift-frontend)"
clang="$(xcrun --sdk macosx --find clang)"
target="$(uname -m)-apple-macosx26.0"
compile_test() {
  local name="$1"
  shift
  "$frontend" -emit-object -O -module-name "$name" -parse-as-library -swift-version 5 -sdk "$sdk" \
    -target "$target" -module-cache-path "$out/cache/modules" "$@" -o "$out/cache/$name.o"
  "$clang" -target "$target" -isysroot "$sdk" -L"$(dirname "$frontend")/../lib/swift/macosx" \
    -L"$sdk/usr/lib/swift" -Wl,-rpath,/usr/lib/swift "$out/cache/$name.o" -o "$out/$name"
}
# 测试本身有程序入口，不把菜单栏应用的入口一起链接。
files=()
for f in "$src"/Sources/*.swift; do
  if [[ "$f" != */Main.swift ]]; then files+=("$f"); fi
done
compile_test StableCheck "${files[@]}" "$top/Tests/StableCheck.swift"
"$out/StableCheck" | tee "$out/StableCheck.txt"
grep -qx 'TOTAL 80' "$out/StableCheck.txt"
compile_test PacketCheck "$src/Sources/OCRFrames.swift" "$top/Tests/PacketCheck.swift"
"$out/PacketCheck" | tee "$out/PacketCheck.txt"
grep -q '^PASS 148 ' "$out/PacketCheck.txt"
compile_test MarginCheck "$src/Sources/OCRFrames.swift" "$src/Worker/VisionOCR.swift" "$top/Tests/MarginCheck.swift"
"$out/MarginCheck" | tee "$out/MarginCheck.txt"
grep -qx 'PASS MarginCheck 8' "$out/MarginCheck.txt"
compile_test LayoutCheck "$src/Sources/OCRFrames.swift" "$src/Worker/VisionOCR.swift" "$top/Tests/LayoutCheck.swift"
"$out/LayoutCheck" | tee "$out/LayoutCheck.txt"
grep -qx 'PASS LayoutCheck 27' "$out/LayoutCheck.txt"
compile_test FixCheck "${files[@]}" "$top/Tests/FixCheck.swift"
"$out/FixCheck" | tee "$out/FixCheck.txt"
grep -qx 'PASS FixCheck' "$out/FixCheck.txt"
compile_test TriggerKeyCheck "${files[@]}" "$top/Tests/TriggerKeyCheck.swift"
"$out/TriggerKeyCheck" | tee "$out/TriggerKeyCheck.txt"
grep -q '^PASS TriggerKeyCheck ' "$out/TriggerKeyCheck.txt"
compile_test FreezeCheck "${files[@]}" "$top/Tests/FreezeCheck.swift"
"$out/FreezeCheck" | tee "$out/FreezeCheck.txt"
grep -q '^PASS FreezeCheck ' "$out/FreezeCheck.txt"
compile_test OCRTimeoutCheck "${files[@]}" "$top/Tests/OCRTimeoutCheck.swift"
# 故障替身只能与测试程序同目录，不能用应用内的真实助手做故障注入。
fixture="$out/cache/timeout-fixture"
mkdir "$fixture"
cp "$out/OCRTimeoutCheck" "$fixture/OCRTimeoutCheck"
cp "$out/OCRTimeoutCheck" "$fixture/LightOCR"
"$fixture/OCRTimeoutCheck" | tee "$out/OCRTimeoutCheck.txt"
grep -qx 'PASS OCRTimeoutCheck' "$out/OCRTimeoutCheck.txt"
compile_test StalledReader "$src/Sources/OCRFrames.swift" "$src/Worker/Reader.swift" "$top/Tests/StalledVision.swift"
fixture="$out/cache/exit-fixture"
mkdir "$fixture"
cp "$out/OCRTimeoutCheck" "$fixture/OCRTimeoutCheck"
cp "$out/StalledReader" "$fixture/LightOCR"
"$fixture/OCRTimeoutCheck" | tee "$out/ReaderExitCheck.txt"
grep -qx 'PASS Reader exit' "$out/ReaderExitCheck.txt"
codesign --verify --deep --strict --verbose=2 "$out/Light Translate.app"
printf 'PASS 80 + 148 offline checks, MarginCheck, LayoutCheck, FixCheck, TriggerKeyCheck, FreezeCheck, OCRTimeoutCheck and Reader exit. Built %s\n' "$out/Light Translate.app"
