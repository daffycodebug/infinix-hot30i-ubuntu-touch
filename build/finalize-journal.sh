#!/system/bin/sh
# Last step: recreate the ext4 journal of the finished system image. Editing the image
# leaves copies of old blocks (earlier versions of the device files) in the journal, which
# zeroing the free space doesn't reach. Run on the phone after sysimg.sh.
B=/data/x669c-build
set -e
e2fsck -fy $B/system.img >/dev/null || true
tune2fs -O ^has_journal $B/system.img
tune2fs -O has_journal $B/system.img
e2fsck -fy $B/system.img | tail -1 || true
e2fsck -fn $B/system.img | tail -1
sha256sum $B/system.img
