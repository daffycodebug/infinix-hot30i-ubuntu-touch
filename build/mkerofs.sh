#!/system/bin/sh
# X669C image, step 3: build the new rootfs.erofs from the cleaned staged tree (legacy,
# uncompressed format: the 4.19 kernel has no EROFS_FS_ZIP), then gzip it for the system seed.
B=/data/x669c-build
L=$B/mkerofs.log
mkdir -p /sys/fs/cgroup/uid_0/x669c-build 2>/dev/null && echo $$ > /sys/fs/cgroup/uid_0/x669c-build/cgroup.procs
exec >$L 2>&1
umount $B/m/dev 2>/dev/null; umount $B/m/proc 2>/dev/null
M=/halium/merged
echo "$(date +%T) mkfs start"
rm -f $B/rootfs.erofs
$M/lib/ld-linux-aarch64.so.1 --library-path $M/lib/aarch64-linux-gnu:$M/usr/lib/aarch64-linux-gnu \
    $B/erofs/x/usr/bin/mkfs.erofs $B/rootfs.erofs $B/m || { echo "mkfs FAILED"; exit 1; }
ls -l $B/rootfs.erofs
echo "$(date +%T) sha"
sha256sum $B/rootfs.erofs
echo "$(date +%T) verify"
# The staged tree is an overlay: without xino its inode numbers collide between layers and
# mkfs.erofs 1.0 took different files for hard links. Compare metadata and every file's hash.
chcon u:object_r:vold_data_file:s0 $B/rootfs.erofs
mkdir -p $B/t; mount -t erofs -o ro,loop,context=u:object_r:rootfs:s0 $B/rootfs.erofs $B/t
for d in m t; do
    (cd $B/$d && ls -lnRa . | awk '{ if (NF >= 8) { $2=""; $6=""; $7="" } print }' > $B/ls.$d)
    (cd $B/$d && find . -type f | sort | xargs -n 200 sha256sum > $B/sha.$d)
done
umount $B/t
echo "metadata diff lines: $(diff $B/ls.m $B/ls.t | wc -l)"
echo "content diff lines: $(diff $B/sha.m $B/sha.t | wc -l)  (files: $(wc -l < $B/sha.m))"
diff $B/ls.m $B/ls.t | head -20
diff $B/sha.m $B/sha.t | head -20
echo "$(date +%T) done"
