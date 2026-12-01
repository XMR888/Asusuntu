#!/usr/bin/env bash
# Linux host; the prepare command is entirely offline.
set -euo pipefail
export LC_ALL=C
here=$(cd "$(dirname "$0")" && pwd)
manifest="$here/stock-61.manifest"
fail() { echo "СТОП. $*" >&2; exit 1; }
verify() {
    awk '{print $1 "  " $2}' "$manifest" | (cd "$1"; sha256sum -c -)
}
case ${1:-} in
prepare)
    [[ $# == 3 ]] || fail "prepare <RAW.zip> <новый каталог>"
    raw=$(realpath -e "$2")
    printf '%s  %s\n' 2cb62b93a0bf13768f2365a3aa7821a91af1e5268fe88a36d388691bee26269a "$raw" | sha256sum -c -
    mkdir -- "$3"
    mapfile -t members < <(awk '{print $2}' "$manifest")
    unzip -qq "$raw" "${members[@]}" -d "$3"
    verify "$3"
    exit 0
    ;;
flash)
    [[ $# == 2 ]] || fail "flash <проверенный каталог>"
    stock=$(realpath -e "$2")
    verify "$stock"
    ;;
*) fail "Используйте prepare или flash согласно README." ;;
esac

[[ $(adb devices | awk '$2 == "device" {n++} END {print n+0}') == 1 ]] || fail "Нужен один авторизованный Android по USB."
prop() { adb -d shell getprop "$1" | tr -d '\r'; }
[[ $(prop ro.product.model) == ZS590KS && $(prop ro.product.name) == RU_I006D ]] || fail "Модель или SKU отличается."
[[ $(prop ro.build.version.incremental) == 33.0210.0210.269 && $(prop ro.boot.slot_suffix) == _a ]] || fail "Требуется штатная .269 в слоте A."
[[ $(prop sys.boot_completed) == 1 && $(prop ro.boot.flash.locked) == 0 ]] || fail "Нужен загрузившийся Android с разблокированным загрузчиком."
serial=$(adb -d get-serialno)
adb -d reboot bootloader
export ANDROID_SERIAL="$serial"
for ((i=0; i<60; i++)); do
    if fastboot devices | awk -v id="$serial" '$1 == id && $2 == "fastboot" {ok=1} END {exit !ok}'; then break; fi
    sleep 1
done
fastboot devices | awk -v id="$serial" '$1 == id && $2 == "fastboot" {ok=1} END {exit !ok}' || fail "Телефон не появился в fastboot."
bash "$here/check-fastboot.sh"
fb() { fastboot -s "$serial" "$@"; }
getvar() {
    local line
    line=$(fb getvar "$1" 2>&1) || fail "Недоступна переменная $1."
    awk -v key="$1:" '{sub(/\r$/, ""); sub(/^\(bootloader\)[[:space:]]+/, ""); if ($1 == key) print $2}' <<< "$line"
}
[[ $(getvar slot-successful:a) == yes && $(getvar slot-unbootable:a) == no ]] || fail "Слот A ещё не подтвердил успешную загрузку."
while read -r hash member part; do
    target=${part}_a
    size=$(stat -c %s "$stock/$member")
    if [[ $part == super ]]; then
        target=super
        size=7516192768
    fi
    capacity=$(getvar "partition-size:$target")
    [[ $capacity =~ ^0[xX][[:xdigit:]]+$ && $((capacity)) -ge $size ]] || fail "Недостаточный или неизвестный размер $target."
done < "$manifest"

echo 'Будут перезаписаны прошивка слота A и общий super, затем стёрты все данные. Для продолжения введите ERASE ANDROID.' >/dev/tty
IFS= read -r answer </dev/tty
[[ $answer == 'ERASE ANDROID' ]] || fail "Отмена."
while read -r hash member part; do
    if [[ $part == super ]]; then
        fb erase super
        fb -S 256M flash super "$stock/$member"
    else
        fb -S 256M flash "${part}_a" "$stock/$member"
    fi
done < "$manifest"
fb -w
fb reboot
echo "Завершите мастер Android и проверьте версию .61 по README."
