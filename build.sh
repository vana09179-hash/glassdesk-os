#!/usr/bin/env bash
# ============================================================================
#  GlassDesk ISO builder.  Ubuntu 24.04 (noble) base -> live ISO + installer.
#  Run as root on an Ubuntu 24.04 host (GitHub Actions does this for you):
#     sudo bash build.sh
#  Result: out/GlassDesk-<ver>-amd64.iso  (BIOS + UEFI, USB/DVD hybrid)
# ============================================================================
set -euo pipefail
cd "$(dirname "$(readlink -f "$0")")"

NAME=GlassDesk
VER="${GLASSDESK_VERSION:-1.0}"
SUITE=noble
MIRROR=http://archive.ubuntu.com/ubuntu/
ROOT=$PWD
WORK=$ROOT/work
CH=$WORK/chroot
ISO=$WORK/iso
OUT=$ROOT/out

log() { printf '\n\033[1;36m[%(%H:%M:%S)T] %s\033[0m\n' -1 "$*"; }

[[ $EUID -eq 0 ]] || { echo "Run as root: sudo bash build.sh"; exit 1; }

umount_all() {
  for m in run sys proc dev/pts dev; do
    mountpoint -q "$CH/$m" 2>/dev/null && umount -lf "$CH/$m" || true
  done
}
trap umount_all EXIT

log "Host tools"
apt-get update -q
apt-get install -y -q debootstrap squashfs-tools xorriso mtools dosfstools \
  grub-common grub-pc-bin grub-efi-amd64-bin

log "Clean work dir"
umount_all
rm -rf "$WORK"
mkdir -p "$CH" "$ISO/casper" "$ISO/boot/grub" "$ISO/.disk" "$OUT"

log "Bootstrap Ubuntu $SUITE"
debootstrap --arch=amd64 --variant=minbase "$SUITE" "$CH" "$MIRROR"

mount --bind /dev     "$CH/dev"
mount --bind /dev/pts "$CH/dev/pts"
mount -t proc  proc   "$CH/proc"
mount -t sysfs sysfs  "$CH/sys"
mount -t tmpfs tmpfs  "$CH/run"
rm -f "$CH/etc/resolv.conf"
cp -L /etc/resolv.conf "$CH/etc/resolv.conf"

log "Stage 1: packages, themes, browser (inside chroot)"
cp chroot/setup.sh chroot/post.sh "$CH/tmp/"
chroot "$CH" /bin/bash /tmp/setup.sh

log "Stage 2: GlassDesk files"
# plain cp -r as root => files owned by root, exec bits fixed in post.sh
cp -r overlay/. "$CH/"

log "Stage 3: finishing (inside chroot)"
chroot "$CH" /bin/bash /tmp/post.sh "$VER"

umount_all

log "Kernel + initrd"
KVER=$(ls "$CH"/boot/vmlinuz-* | sed 's|.*/vmlinuz-||' | sort -V | tail -1)
cp "$CH/boot/vmlinuz-$KVER"    "$ISO/casper/vmlinuz"
cp "$CH/boot/initrd.img-$KVER" "$ISO/casper/initrd"

log "Manifest + size"
chroot "$CH" dpkg-query -W --showformat='${Package} ${Version}\n' > "$ISO/casper/filesystem.manifest"
du -sx --block-size=1 "$CH" | cut -f1 > "$ISO/casper/filesystem.size"

log "SquashFS (xz, takes a while)"
mksquashfs "$CH" "$ISO/casper/filesystem.squashfs" \
  -comp xz -b 1M -Xdict-size 100% -noappend -no-progress \
  -e "$CH/proc/*" "$CH/sys/*" "$CH/dev/*" "$CH/run/*" "$CH/tmp/*"

echo "$NAME $VER \"Liquid\" - Release amd64 ($(date +%Y%m%d))" > "$ISO/.disk/info"
cp iso/grub.cfg "$ISO/boot/grub/grub.cfg"

log "ISO image"
ISO_FILE="$OUT/$NAME-$VER-amd64.iso"
grub-mkrescue -o "$ISO_FILE" "$ISO" -- -volid GLASSDESK
( cd "$OUT" && sha256sum "$(basename "$ISO_FILE")" > SHA256SUMS )

log "Done: $ISO_FILE ($(du -h "$ISO_FILE" | cut -f1))"
