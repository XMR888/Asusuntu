#!/usr/bin/env bash
# Run in Terminal on the phone after starting Ubuntu from USB.
set -euo pipefail
export LC_ALL=C
fail() { echo "СТОП. $*" >&2; exit 1; }
[[ $EUID == 0 ]] || fail "Запустите через sudo."
[[ $# == 0 || ( $# == 1 && $1 == --check ) ]] || fail "Допустим только параметр --check."

parts=/dev/disk/by-partlabel
source_img=/userdata/ubuntu.img.zst
image_sha=a969be954a54aa0f24342392cf4f11d303a8e0d609be9be01b337908b525cb27
archive_sha=45778939124b9ee3a3f19a584b3cb4b07f90bed1adfd8b3470769f6e5b542cf2
check_sha() { printf '%s  %s\n' "$1" "$2" | sha256sum -c --status || fail "Ошибка SHA-256 для $2."; }

tr ' ' '\n' < /proc/cmdline | grep -Fxq androidboot.slot_suffix=_a || fail "Нужен активный слот A."
[[ $(findmnt -n -o FSTYPE --mountpoint /userdata) == ext4 ]] || fail "Нет носителя ext4 на /userdata."
usb=$(readlink -e "$(findmnt -n -o SOURCE --mountpoint /userdata)")
[[ $(blkid -s LABEL -o value "$usb") == UTDATA ]] || fail "Нужна метка UTDATA."
[[ $(readlink -e "/sys/class/block/${usb##*/}") == */usb[0-9]*/* ]] || fail "Ubuntu должна работать с USB."
[[ -f $source_img && ! -L $source_img ]] || fail "Скопируйте ubuntu.img.zst в корень флешки."

# Verify the two stock partitions consumed by the boot image before any write.
check_sha 49491cc19fe9b9068c58fe9ec847c77c2c57ee6e469fcdb00a8737c38a6ce84b "$parts/vendor_boot_a"
# The factory image covers the first 8 MiB of the 24 MiB DTBO partition.
dtbo=$(head -c 8388608 "$parts/dtbo_a" | sha256sum)
[[ ${dtbo%% *} == 1fe0eb5997dfa4c9f68a588dac78fd5e48f4badf01dd45c9519f489fd277f11a ]] || fail "dtbo_a отличается от .61."
target=$(readlink -e "$parts/userdata") || fail "Нет GPT-раздела userdata."
sys=$(readlink -e "/sys/class/block/${target##*/}")
[[ -b $target && -f $sys/partition && $target != "$usb" && $sys != */usb[0-9]*/* ]] || fail "Не найден отдельный внутренний раздел."
grep -Fxq 'PARTNAME=userdata' "$sys/uevent" || fail "Не совпало имя раздела GPT."
unused() {
    if grep -Fq " $(cat "$sys/dev") " /proc/self/mountinfo || compgen -G "$sys/holders/*" >/dev/null; then
        fail "userdata занят. Остановите установку."
    fi
}
unused
[[ $(blockdev --getro "$target") == 0 && $(blockdev --getsize64 "$target") -gt 6000000000 ]] || fail "Проверьте размер и доступность userdata."
check_sha "$archive_sha" "$source_img"
echo "Проверены USB, образ, слот A и штатные vendor_boot/dtbo. Цель форматирования: $target (userdata)."
[[ ${1:-} != --check ]] || exit 0

mnt=$(mktemp -d)
cleanup() {
    if mountpoint -q "$mnt"; then umount "$mnt" || return 1; fi
    rmdir "$mnt"
}
trap cleanup EXIT
echo 'Будут стёрты ВСЕ данные во внутреннем userdata. Для продолжения введите ERASE userdata на телефоне.' >/dev/tty
IFS= read -r answer </dev/tty
[[ $answer == 'ERASE userdata' ]] || fail "Отмена."
unused
mkfs.ext4 -q -F -L ASUSUNTU -O none,has_journal,ext_attr,resize_inode,dir_index,filetype,extent,64bit,flex_bg,sparse_super,large_file,huge_file,dir_nlink,extra_isize,metadata_csum "$target"
mount -t ext4 -o nodev,nosuid "$target" "$mnt"
zstd -dc -- "$source_img" > "$mnt/ubuntu.img.tmp"
sync -f "$mnt"
check_sha "$image_sha" "$mnt/ubuntu.img.tmp"
mv -- "$mnt/ubuntu.img.tmp" "$mnt/ubuntu.img"
sync -f "$mnt"
umount "$mnt"
e2fsck -fn "$target"
echo "Готово. Выключите телефон и войдите кнопками в загрузчик для пробного запуска boot-internal.img."
