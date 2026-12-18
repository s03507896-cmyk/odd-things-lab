#!/bin/zsh
# 在 Mac 上双击构建，或用 /bin/zsh build.command 指定输出的 .app 路径。
set -euo pipefail
cd "$(dirname "$0")"
out="${1:-../build/桌面晾衣绳.app}"
if [[ "$out" != *.app ]]; then
  print -u2 '请指定一个以 .app 结尾的输出路径。'
  exit 2
fi
temp=$(mktemp -d -t photoline-build)
mkdir -p "$out/Contents/MacOS" "$out/Contents/Resources"
cp Info.plist "$out/Contents/Info.plist"
cp ../index.html "$out/Contents/Resources/toy.html"
cp PhotoLine.icns "$out/Contents/Resources/"
sdk=$(/usr/bin/xcrun --sdk macosx --show-sdk-path)
for arch in arm64 x86_64; do
  /usr/bin/xcrun swiftc -swift-version 5 -O -sdk "$sdk" -target "$arch-apple-macosx13.0" \
    -module-name PhotoLine -file-prefix-map "$PWD"=. main.swift PhotoMemory.swift -o "$temp/$arch"
done
/usr/bin/lipo -create "$temp/arm64" "$temp/x86_64" -output "$temp/PhotoLine"
/usr/bin/strip -x "$temp/PhotoLine"
mv "$temp/PhotoLine" "$out/Contents/MacOS/PhotoLine"
rm -f "$temp/arm64" "$temp/x86_64"
rmdir "$temp"
/usr/bin/codesign --force --sign - --timestamp=none "$out"
/usr/bin/codesign --verify --deep --strict "$out"
architectures="$(/usr/bin/lipo -archs "$out/Contents/MacOS/PhotoLine")"
[[ "$architectures" == *arm64* && "$architectures" == *x86_64* ]] || exit 3
print '已构建 Mac 通用版。此为本地签名，未做发行公证。'
