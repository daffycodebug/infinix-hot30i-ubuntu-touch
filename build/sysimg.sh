#!/system/bin/sh
# X669C image, step 4: new system image (same size as system_a, the content fits) = current system_a with the gzipped rootfs seed,
# the device files, the patched launcher and the Android-side "Ubuntu" switch app.
B=/data/x669c-build
L=$B/sysimg.log
mkdir -p /sys/fs/cgroup/uid_0/x669c-build 2>/dev/null && echo $$ > /sys/fs/cgroup/uid_0/x669c-build/cgroup.procs
exec >$L 2>&1
set -e
D=/data/ubuntu-gsi
S=$B/system.img
R=$B/sys
VER="x669c-ubuntu-touch $(date +%Y.%m.%d)"
echo "$(date +%T) gzip rootfs"
[ -f $B/rootfs.erofs.gz ] || { gzip -c -6 $B/rootfs.erofs > $B/rootfs.erofs.gz.tmp && mv $B/rootfs.erofs.gz.tmp $B/rootfs.erofs.gz; }
HASH=$(sha256sum $B/rootfs.erofs | cut -d" " -f1)
echo "$(date +%T) gzip android-rootfs"
[ -f $B/android-rootfs.img.gz ] || { gzip -c -6 $D/android-rootfs.img > $B/android-rootfs.img.gz.tmp && mv $B/android-rootfs.img.gz.tmp $B/android-rootfs.img.gz; }
ls -l $B/*.gz
echo "$(date +%T) copy system_a"
dd if=/dev/block/mapper/system_a of=$S bs=4M 2>&1 | tail -1
e2fsck -fy $S || true
chcon u:object_r:vold_data_file:s0 $S
mkdir -p $R
mount -t ext4 -o loop,rw $S $R || { umount $R 2>/dev/null; e2fsck -fy -E unshare_blocks $S || true; mount -t ext4 -o loop,rw $S $R; }
G=$R/system/usr/share/ubuntu-gsi
X=$R/system/usr/share/x669c
echo "$(date +%T) modify"
rm -f $G/rootfs.erofs
cp $B/rootfs.erofs.gz $G/rootfs.erofs.gz
echo "$HASH  rootfs.erofs" > $G/rootfs.erofs.sha256
mkdir -p $X/files
for f in pre-pivot.sh halium_mounts.sh halium-minimedia.sh nsrun.sh mtp-on.sh usb-watch.sh \
         x669c-switchd.sh android-wifi-off.sh umtprd umtprd.conf hci_vhci.ko magiskpolicy ubuntu.rule; do
    cp $D/$f $X/files/$f
done
chmod 644 $X/files/*; chmod 755 $X/files/umtprd $X/files/magiskpolicy $X/files/*.sh
cp $B/android-rootfs.img.gz $X/
[ -f $X/ubuntu-gsi-stop-android-ui.orig ] || mv $R/system/bin/ubuntu-gsi-stop-android-ui $X/ubuntu-gsi-stop-android-ui.orig
cp /data/local/tmp/x669c-img/stop-ui-wrapper $R/system/bin/ubuntu-gsi-stop-android-ui
cp /data/local/tmp/x669c-img/ubuntu-gsi-launcher $R/system/bin/ubuntu-gsi-launcher
chown root:shell $R/system/bin/ubuntu-gsi-stop-android-ui $R/system/bin/ubuntu-gsi-launcher
chmod 755 $R/system/bin/ubuntu-gsi-stop-android-ui $R/system/bin/ubuntu-gsi-launcher
mkdir -p $R/system/app/X669CUbuntuSwitch
cp /data/local/tmp/x669c-img/x669c-ubuntu-switch.apk $R/system/app/X669CUbuntuSwitch/X669CUbuntuSwitch.apk
chmod 755 $R/system/app/X669CUbuntuSwitch; chmod 644 $R/system/app/X669CUbuntuSwitch/X669CUbuntuSwitch.apk
echo "$VER" > $X/version
cp /data/local/tmp/x669c-img/README.txt $X/README.txt 2>/dev/null || true
chmod -R go-w $X; chmod 755 $X $X/files
chcon -R u:object_r:system_file:s0 $X $G/rootfs.erofs.gz $G/rootfs.erofs.sha256 $R/system/app/X669CUbuntuSwitch \
    $R/system/bin/ubuntu-gsi-stop-android-ui $R/system/bin/ubuntu-gsi-launcher
ls -lZ $X $X/files $G $R/system/bin/ubuntu-gsi-*
df -h $R
umount $R
echo "$(date +%T) fsck"
e2fsck -fy $S || true
e2fsck -fn $S
ls -l $S
echo "$(date +%T) sha"
sha256sum $S
echo "$(date +%T) done"
