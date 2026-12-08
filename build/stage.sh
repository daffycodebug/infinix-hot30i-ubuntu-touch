#!/system/bin/sh
# X669C shareable image, step 1 (Android namespace, root): a writable copy-on-write view of
# the live system (base rootfs.erofs + current overlay upper) in /data/x669c-build/m, so it
# can be cleaned without touching the running phone.
B=/data/x669c-build
set -e
mkdir -p $B/m $B/st
if ! mountpoint -q $B/st; then
    [ -f $B/stage.img ] || { truncate -s 3G $B/stage.img; mke2fs -t ext4 -F -q $B/stage.img; }
    chcon u:object_r:vold_data_file:s0 $B/stage.img
    mount -t ext4 -o loop,noatime $B/stage.img $B/st
fi
mkdir -p $B/st/up $B/st/work
mountpoint -q $B/m || mount -t overlay overlay \
    -o lowerdir=/data/uhl_overlay/upper:/halium/base,upperdir=$B/st/up,workdir=$B/st/work,xino=on $B/m
mountpoint -q $B/m/proc || mount -t proc proc $B/m/proc
mountpoint -q $B/m/dev || mount --bind /dev $B/m/dev
echo staged
