#!/bin/bash
set -euo pipefail
if [[ $# != 1 ]]; then
  echo "用法：./build.sh <构建输出目录>" >&2
  exit 2
fi
root="$(cd "$(dirname "$0")" && pwd -P)"
mkdir -p "$1"
out="$(cd "$1" && pwd -P)"
app="$out/Light Translate.app"
if [[ -e "$app" ]]; then
  echo "已有同名应用，请另选输出目录。" >&2
  exit 1
fi
mkdir -p "$out/cache/modules" "$out/cache/tmp"
export TMPDIR="$out/cache/tmp"
sdk="$(xcrun --sdk macosx --show-sdk-path)"
frontend="$(xcrun --sdk macosx --find swift-frontend)"
clang="$(xcrun --sdk macosx --find clang)"
target="$(uname -m)-apple-macosx26.0"

# 主程序与按需加载的本机识别工具分别编译，两者不依赖第三方包。
compile() {
  local module="$1"
  shift
  "$frontend" -emit-object -O -module-name "$module" -parse-as-library -swift-version 5 \
    -sdk "$sdk" -target "$target" -module-cache-path "$out/cache/modules" \
    "$@" -o "$out/cache/$module.o"
  "$clang" -target "$target" -isysroot "$sdk" \
    -L"$(dirname "$frontend")/../lib/swift/macosx" -L"$sdk/usr/lib/swift" -Wl,-rpath,/usr/lib/swift \
    "$out/cache/$module.o" -o "$out/cache/$module"
}
compile QingTranslate "$root"/Sources/*.swift
compile LightOCR "$root"/Sources/OCRFrames.swift "$root"/Worker/*.swift
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources"
cp "$out/cache/QingTranslate" "$out/cache/LightOCR" "$app/Contents/MacOS/"
codesign --sign - --options runtime --timestamp=none "$app/Contents/MacOS/LightOCR"
cp "$root/Resources/Info.plist" "$app/Contents/"
cp "$root/Resources/Light.icns" "$app/Contents/Resources/"
plutil -lint "$app/Contents/Info.plist"
codesign --sign - --options runtime --timestamp=none "$app"
codesign --verify --deep --strict --verbose=2 "$app"
printf '已生成 %s\n' "$app"
