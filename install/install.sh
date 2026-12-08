#!/bin/sh
# Ubuntu Touch for Infinix Hot 30i (X669C) - installer for Linux/macOS (see README.txt)
set -e
cd "$(dirname "$0")"
FB=${FASTBOOT:-fastboot}
IMG=x669c-ubuntu-touch-system.img
# the GitHub release ships the image in parts (2 GB asset limit)
[ -f $IMG ] || { [ -f $IMG.part1 ] && cat $IMG.part1 $IMG.part2 $IMG.part3 > $IMG; }
[ -f $IMG ] || { echo "$IMG not found: download all release files into this folder"; exit 1; }
echo "THIS ERASES EVERYTHING ON THE PHONE. Needs an unlocked bootloader and stock firmware 240314V613."
printf "Continue? [y/N] "; read a; [ "$a" = y ] || exit 1
echo "Put the phone in bootloader (fastboot) mode."
$FB devices
$FB --disable-verity --disable-verification flash vbmeta vbmeta-disabled.img
$FB -w    # here, in the bootloader: fastbootd on this phone can't see userdata
$FB reboot fastboot
$FB snapshot-update cancel 2>/dev/null || true
$FB delete-logical-partition product_a 2>/dev/null || true
$FB delete-logical-partition product_b 2>/dev/null || true
$FB flash system x669c-ubuntu-touch-system.img
$FB reboot
echo "Done. First boot takes about 5 minutes."
