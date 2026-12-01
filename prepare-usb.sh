#!/usr/bin/env bash
# Run on the Linux host. The images are in asusuntu/ next to this script.
set -euo pipefail
export LC_ALL=C
fail() { echo "СТОП. $*" >&2; exit 1; }
[[ $EUID == 0 && $# == 1 ]] || fail "sudo bash prepare-usb.sh /dev/disk/by-id/usb-…-part1"
here=$(cd "$(dirname "$0")" && pwd)
images="$here/asusuntu"
[[ $1 == /dev/disk/by-id/usb-*-part[0-9]* ]] || fail "Укажите устойчивое имя USB-раздела из /dev/disk/by-id/."
part=$(readlink -e "$1") || fail "Раздел не найден."
sys=$(readlink -e "/sys/class/block/${part##*/}")
[[ -b $part && -f $sys/partition && $sys == */usb[0-9]*/* ]] || fail "Требуется раздел внешнего USB-накопителя."
disk=/dev/$(lsblk -dnro PKNAME "$part")
[[ $(lsblk -dnro TRAN "$disk") == usb ]] || fail "Устройство не подключено по USB."
[[ $(blockdev --getsize64 "$part") -ge 6800000000 ]] || fail "Для образов и первой загрузки нужен раздел от 6,8 ГБ."
unused() {
    [[ $(readlink -e "$1") == "$part" && $(readlink -e "/sys/class/block/${part##*/}") == "$sys" ]] || fail "USB-устройство изменилось."
    if lsblk -nrpo MOUNTPOINT "$disk" | grep -q '[^[:space:]]'; then fail "Отмонтируйте разделы выбранного USB-диска."; fi
    if compgen -G "$sys/holders/*" >/dev/null; then fail "USB-раздел занят."; fi
}
unused "$1"
(cd "$images" && sha256sum -c SHA256SUMS)
lsblk -o NAME,SIZE,MODEL,TYPE,MOUNTPOINT "$disk"
echo "Будут стёрты данные на $part. Для продолжения введите ERASE USB." >/dev/tty
IFS= read -r answer </dev/tty
[[ $answer == 'ERASE USB' ]] || fail "Отмена."
unused "$1"
mnt=$(mktemp -d)
cleanup() {
    if mountpoint -q "$mnt"; then umount "$mnt" || return 1; fi
    rmdir "$mnt"
}
trap cleanup EXIT
mkfs.ext4 -q -F -L UTDATA -O none,has_journal,ext_attr,resize_inode,dir_index,filetype,extent,64bit,flex_bg,sparse_super,large_file,huge_file,dir_nlink,extra_isize,metadata_csum "$part"
mount -t ext4 -o nodev,nosuid "$part" "$mnt"
cp -- "$images/ubuntu.img.zst" "$mnt/"
install -m 0644 "$here/install-internal.sh" "$mnt/install-internal.sh"
(cd "$mnt"; zstd -d ubuntu.img.zst -o ubuntu.img; sha256sum -c "$images/ubuntu.img.sha256")
sync -f "$mnt"
echo "Флешка UTDATA готова."
