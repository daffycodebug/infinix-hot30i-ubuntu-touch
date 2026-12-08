#!/system/bin/sh
# Whole image rebuild on the phone: stage -> clean -> rootfs.erofs (+verify) -> system image.
# The staged tree sees the live system as its lower layer, so anything the running phone
# writes after the clean step would end up in the image: NetworkManager (leases, seen
# BSSIDs, secret_key, new connections) is stopped for the duration, and the finished
# rootfs is checked for network/Bluetooth state before the system image is built.
B=/data/x669c-build
mkdir -p /sys/fs/cgroup/uid_0/x669c-build 2>/dev/null && echo $$ > /sys/fs/cgroup/uid_0/x669c-build/cgroup.procs
exec > $B/rebuild.log 2>&1
ct() { P=$(pidof systemd | tr " " "\n" | head -1); nsenter -t $P -m -p -- chroot /halium/merged /usr/bin/env PATH=/usr/sbin:/usr/bin:/sbin:/bin "$@"; }
echo "$(date +%T) stop NetworkManager"
ct systemctl stop NetworkManager
echo "$(date +%T) stage"
sh /data/local/tmp/x669c-img/stage.sh || { echo "stage FAILED"; ct systemctl start NetworkManager; exit 1; }
echo "$(date +%T) clean"
cp /data/local/tmp/x669c-img/clean.sh $B/m/x669c-clean.sh
env -i PATH=/usr/sbin:/usr/bin:/sbin:/bin HOME=/root chroot $B/m /bin/bash /x669c-clean.sh 2>&1 | tail -8
rm -f $B/m/x669c-clean.sh
echo "$(date +%T) erofs"
sh /data/local/tmp/x669c-img/mkerofs.sh
ct systemctl start NetworkManager
grep -v "^	" $B/mkerofs.log | grep -v "sha256sum:" | grep -E "diff lines|^[0-9a-f]{64}"
echo "$(date +%T) privacy check"
mkdir -p $B/t
mount -t erofs -o ro,loop,context=u:object_r:rootfs:s0 $B/rootfs.erofs $B/t || { echo "check mount FAILED"; exit 1; }
LEAK=""
for d in etc/NetworkManager/system-connections var/lib/NetworkManager var/lib/bluetooth var/lib/ofono \
         var/lib/AccountsService/icons var/log/journal; do
    [ -n "$(ls -A $B/t/$d 2>/dev/null)" ] && LEAK="$LEAK $d"
done
[ -f $B/t/var/lib/AccountsService/users/phablet ] && LEAK="$LEAK users/phablet"
[ -n "$(ls -A $B/t/home/phablet/.local 2>/dev/null)" ] && LEAK="$LEAK home/.local"
umount $B/t
if [ -n "$LEAK" ]; then echo "privacy check FAILED:$LEAK"; exit 1; fi
echo "privacy check ok"
rm -f $B/rootfs.erofs.gz $B/android-rootfs.img.gz $B/ls.* $B/sha.*
echo "$(date +%T) system image"
sh /data/local/tmp/x669c-img/sysimg.sh
tail -4 $B/sysimg.log
echo "$(date +%T) ALL DONE"
