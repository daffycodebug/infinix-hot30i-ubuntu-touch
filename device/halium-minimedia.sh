# /data/ubuntu-gsi/halium-minimedia.sh — inside a private mount namespace (nsrun.sh).
# Halium's minimediaservice hosts CameraService plus stub framework services
# (activity, permission, appops, ...) that Android's cameraserver waits for while
# system_server is stopped. It needs Halium's /system and bionic, in this namespace only.
H=/halium/android/system
mount --bind $H /system || exit 1
for d in $H/apex/*; do n=${d##*/}; [ -d /apex/$n ] && mount --bind $d /apex/$n; done
exec /system/bin/minimediaservice
