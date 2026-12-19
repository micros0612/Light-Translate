#!/bin/bash
# 由 run.py 在新建的临时目录中调用，所有工具与安装的应用分开构建。
set -euo pipefail
umask 077
tools="$(cd "$(dirname "$0")" && pwd -P)"
src="$(dirname "$tools")/Source"
checks="$tools/Checks"
demo="$tools/Demo"
testdir="$(dirname "$tools")/Tests"
cd "$1"
mkdir -p cache/modules cache/tmp
export TMPDIR="$PWD/cache/tmp"
sdk="$(xcrun --sdk macosx --show-sdk-path)"
frontend="$(xcrun --sdk macosx --find swift-frontend)"
clang="$(xcrun --sdk macosx --find clang)"
target="$(uname -m)-apple-macosx26.0"

compile() {
    local name="$1"
    shift
    "$frontend" -emit-object -O -module-name "$name" -parse-as-library -swift-version 5 \
        -sdk "$sdk" -target "$target" -module-cache-path "$PWD/cache/modules" \
        "$@" -o "cache/$name.o"
    "$clang" -target "$target" -isysroot "$sdk" -L"$(dirname "$frontend")/../lib/swift/macosx" \
        -L"$sdk/usr/lib/swift" -Wl,-rpath,/usr/lib/swift "cache/$name.o" -o "$name"
}

app=()
for file in "$src"/Sources/*.swift; do
    if [[ "$file" != */Main.swift ]]; then app+=("$file"); fi
done
frame="$src/Sources/OCRFrames.swift"
case "$2" in
    demo)
        mkdir cache/ui cache/stills assets
        cp "$src/Resources/Light.icns" icon.icns
        compile Windows "${app[@]}" "$demo/Windows.swift"
        compile Movie "$demo/Scenes.swift" "$demo/Movie.swift"
        compile Preview "$demo/Scenes.swift" "$demo/Preview.swift"
        compile ExportPNG "$demo/ExportPNG.swift"
        compile Audit "$demo/Audit.swift"
        ;;
    interrupt)
        # 仅故障复测使用阻塞替身，不会启动正式识别助手。
        compile Interrupt "$frame" "$src/Sources/OCRService.swift" "$checks/Interrupt.swift"
        compile LightOCR "$frame" "$src/Worker/Reader.swift" "$testdir/StalledVision.swift"
        ;;
    stress|latency|ocr|labels)
        compile LightOCR "$frame" "$src"/Worker/*.swift
        case "$2" in
            stress) compile Stress "${app[@]}" "$checks/Examples.swift" "$checks/Stress.swift" ;;
            latency) compile Latency "${app[@]}" "$checks/Examples.swift" "$checks/Latency.swift" ;;
            labels) compile Labels "$frame" "$checks/Examples.swift" "$checks/Labels.swift" ;;
            ocr) compile Accuracy "$frame" "$checks/Examples.swift" "$checks/Accuracy.swift" ;;
        esac
        ;;
    *) echo "Use python3 -B Tools/run.py --help" >&2; exit 2 ;;
esac
