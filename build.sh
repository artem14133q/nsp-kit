#!/bin/sh
set -eu
fail() { echo "$*" >&2; exit 1; }
[ "$#" -le 1 ] || fail "Запуск: sh build.sh [папка проекта]"
root=$(CDPATH= cd "$(dirname "$0")" && pwd)
input=$(CDPATH= cd "${1:-$root/input}" && pwd)
keys=${NSP_KEYS:-"$HOME/.switch/prod.keys"}
case "$keys" in /*) ;; *) keys="$PWD/$keys" ;; esac
bin="$root/runtime/tools/bin"
deps="$root/runtime/deps"
for f in app.elf app.json icon.jpg; do
    [ -s "$input/$f" ] || fail "Нет файла $input/$f"
done
for tool in "$bin/elf2nso" "$bin/npdmtool" "$bin/nacptool" "$deps/hacbrewpack/hacbrewpack"; do
    [ -x "$tool" ] || fail "Утилита недоступна: $tool"
done
[ -s "$keys" ] || fail "Нет ключей: $keys. Укажите путь через NSP_KEYS."
id=$(plutil -extract program_id raw "$input/app.json" 2>/dev/null) ||
    id=$(plutil -extract title_id raw "$input/app.json")
id=${id#0x}
echo "$id" | grep -Eq '^[0-9A-Fa-f]{16}$' || fail "Проверьте title_id в app.json"
work=$(mktemp -d "$root/.build.XXXXXXXX")
trap 'rm -rf "$work"' EXIT
cd "$work"
mkdir exefs control
"$bin/elf2nso" "$input/app.elf" exefs/main
"$bin/npdmtool" "$input/app.json" exefs/main.npdm
"$bin/nacptool" --create "${APP_TITLE:-Homebrew}" "${APP_AUTHOR:-Developer}" \
    "${APP_VERSION:-1.0.0}" control/control.nacp --titleid="0x$id"
for lang in AmericanEnglish BritishEnglish Japanese French German LatinAmericanSpanish \
    Spanish Italian Dutch CanadianFrench Portuguese Russian Korean TraditionalChinese \
    SimplifiedChinese BrazilianPortuguese; do
    cp "$input/icon.jpg" "control/icon_$lang.dat"
done
if [ -d "$input/romfs" ]; then
    romfs="$input/romfs"
else
    mkdir romfs
    echo "No bundled assets" > romfs/README.txt
    romfs=romfs
fi
"$deps/hacbrewpack/hacbrewpack" -k "$keys" --titleid "$id" \
    --exefsdir exefs --controldir control --romfsdir "$romfs" --logodir "$deps/logo" \
    --nspdir out --ncadir nca --tempdir temp --backupdir backup
set -- out/*.nsp
[ "$#" -eq 1 ] && [ -s "$1" ] || fail "Не удалось получить один NSP"
mv "$1" "$root/$id.nsp"
echo "Готово: $root/$id.nsp"
