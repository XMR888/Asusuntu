#!/usr/bin/env bash
# Run on the Linux host. Reads variables only.
set -euo pipefail
export LC_ALL=C
fail() { echo "СТОП. $*" >&2; exit 1; }
[[ $# == 0 ]] || fail "Запустите без аргументов."
[[ $(fastboot devices | awk '$2 == "fastboot" {n++} END {print n+0}') == 1 ]] || fail "Подключите ровно один аппарат в fastboot."
check_var() {
    local output
    output=$(fastboot getvar "$1" 2>&1) || fail "Загрузчик не вернул $1."
    if ! tr -d '\r' <<< "$output" | grep -Exq "(\(bootloader\)[[:space:]]+)?$1:[[:space:]]*$2[[:space:]]*"; then
        fail "Для $1 требуется $2."
    fi
    printf '%s = %s\n' "$1" "$2"
}
check_var project ZS590KS
check_var is-userspace no
check_var current-slot a
check_var snapshot-update-status none
check_var unlocked yes
