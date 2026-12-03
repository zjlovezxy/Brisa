#!/bin/zsh
# 编译 Brisa.app（Intel 与 Apple Silicon 合一的通用包，要求 macOS 13 及以上）。
#   ./montar.sh             编译、安装到 /Applications 并打开
#   ./montar.sh --sem-abrir 编译并安装，但不打开
#   ./montar.sh --pacote    编译并生成 dist/Brisa-<版本>.zip，不安装
# 需要 Xcode 命令行工具（xcode-select --install）。
set -e
AQUI="$(cd "$(dirname "$0")" && pwd)"
NOME="Brisa"
VERSAO=$(/usr/libexec/PlistBuddy -c "Print CFBundleShortVersionString" "$AQUI/Info.plist")
OBRA="$(mktemp -d)"
APPB="$OBRA/$NOME.app"
RES="$APPB/Contents/Resources"
mkdir -p "$APPB/Contents/MacOS" "$RES/zh-Hans.lproj"
cp -R "$AQUI/fonte" "$AQUI/web" "$AQUI/icone.svg" "$AQUI/Info.plist" "$OBRA/"
cp "$OBRA/web/estilo.css" "$OBRA/web/tela.js" "$RES/"
cp "$OBRA/Info.plist" "$APPB/Contents/Info.plist"
touch "$RES/zh-Hans.lproj/InfoPlist.strings"

# 图标
SET="$OBRA/icone.iconset"; mkdir -p "$SET"
sips -s format png "$OBRA/icone.svg" --out "$OBRA/icone-1024.png" >/dev/null
for t in 16 32 128 256 512; do
  sips -z $t $t "$OBRA/icone-1024.png" --out "$SET/icon_${t}x${t}.png" >/dev/null
  sips -z $((t*2)) $((t*2)) "$OBRA/icone-1024.png" --out "$SET/icon_${t}x${t}@2x.png" >/dev/null
done
iconutil -c icns "$SET" -o "$RES/icone.icns"

# 分别编译两个架构，再用 lipo 合成一个文件
for arq in arm64 x86_64; do
  swiftc -O -swift-version 5 -target $arq-apple-macos13.0 \
    -framework AppKit -framework WebKit \
    "$OBRA"/fonte/*.swift -o "$OBRA/$NOME-$arq"
done
lipo -create "$OBRA/$NOME-arm64" "$OBRA/$NOME-x86_64" -output "$APPB/Contents/MacOS/$NOME"
codesign --force --deep --sign - -i app.brisa.mac "$APPB" >/dev/null 2>&1

if [[ "$1" == "--pacote" ]]; then
  mkdir -p "$AQUI/dist"
  rm -f "$AQUI/dist/$NOME-$VERSAO.zip"
  ditto -c -k --norsrc --noextattr --keepParent "$APPB" "$AQUI/dist/$NOME-$VERSAO.zip"
  rm -rf "$OBRA"
  echo "安装包：$AQUI/dist/$NOME-$VERSAO.zip"
  exit 0
fi

pkill -x "$NOME" 2>/dev/null || true
rm -rf "/Applications/$NOME.app"
ditto "$APPB" "/Applications/$NOME.app"
rm -rf "$OBRA"
/System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister -f "/Applications/$NOME.app"
[[ "$1" == "--sem-abrir" ]] || open "/Applications/$NOME.app"
echo "已安装：/Applications/$NOME.app"
