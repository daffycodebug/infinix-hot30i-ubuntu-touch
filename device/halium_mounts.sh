# Runs as root in Android's mount namespace. Mounts the Halium 12 system image and
# exposes it to the Ubuntu container (whose root is a recursive slave of /halium/merged)
# as /system and /apex/*, the layout libhybris expects.
set -u
M=/halium/merged
IMG=/data/ubuntu-gsi/android-rootfs.img
mkdir -p /halium/android
if ! mountpoint -q /halium/android; then
    chcon u:object_r:vold_data_file:s0 "$IMG" 2>/dev/null
    mount -t ext4 -o ro,loop "$IMG" /halium/android || { echo "android-rootfs mount failed"; exit 1; }
fi
mkdir -p "$M/system" "$M/apex"
mountpoint -q "$M/system" || mount --bind /halium/android/system "$M/system"
for d in /halium/android/system/apex/*; do
    n=${d##*/}
    mkdir -p "$M/apex/$n"
    mountpoint -q "$M/apex/$n" || mount --bind "$d" "$M/apex/$n"
done
# The vendor blobs were built against VNDK 31; Halium only ships vndk.current.
if [ -d /apex/com.android.vndk.v31 ]; then
    mkdir -p "$M/apex/com.android.vndk.v31"
    mountpoint -q "$M/apex/com.android.vndk.v31" || mount --bind /apex/com.android.vndk.v31 "$M/apex/com.android.vndk.v31"
fi
ls "$M/system/lib64/libhwc2_compat_layer.so" "$M/apex/com.android.runtime/lib64/bionic/libc.so" "$M/apex/com.android.vndk.v31" 2>&1 | head -3
