# /data/ubuntu-gsi/pre-pivot.sh — run (sourced) by ubuntu-gsi-launcher as root in
# Android's mount namespace, right before systemd is started in its own namespaces.
# Device-local fixes for the Infinix X669C (MT6765, 4.19, vendor API 31).
D=/data/ubuntu-gsi

# SELinux can't be switched to permissive on this user-build kernel, so patch the live
# policy instead (rules in ubuntu.rule). The launcher's su domain may not be allowed to
# load policy before su is permissive; phh's su daemon (phhsu_daemon) always is.
if [ -x "$D/magiskpolicy" ] && [ -f "$D/ubuntu.rule" ]; then
    "$D/magiskpolicy" --live --apply "$D/ubuntu.rule" 2>/dev/null \
        || /system/xbin/su -c "$D/magiskpolicy --live --apply $D/ubuntu.rule" \
        || log "pre-pivot: magiskpolicy failed"
fi

# Bluetooth: the stock kernel has the Bluetooth core but no virtual HCI driver, which
# bluebinder (in the container) needs to hand Android's Bluetooth HAL to BlueZ. This
# hci_vhci.ko was built from ACK android-4.19 (ASB-2021-06-05) with the device's
# config and the MTK struct module layout, and hides the controller's broken
# "Synchronization Train" feature bit (source: /usr/local/src/x669c/ in the container).
grep -q '^hci_vhci ' /proc/modules || insmod "$D/hci_vhci.ko" 2>/dev/null \
    || log "pre-pivot: hci_vhci insmod failed"

# Halium 12 system image for libhybris (/system, /apex/* inside the container).
[ -f "$D/halium_mounts.sh" ] && sh "$D/halium_mounts.sh" >/dev/null 2>&1 \
    || log "pre-pivot: halium mounts failed"

# PulseAudio (pulseaudio-modules-droid) loads the audio HAL in-process inside the
# container; the vendor HAL service must not hold the same hardware.
setprop ctl.stop vendor.audio-hal

# The camera app reaches the camera through media.camera (cameraplugin-aal ->
# libcamera_compat_layer). Android's cameraserver hangs waiting for system_server's
# activity service, so host CameraService in Halium's minimediaservice instead, which
# also stubs activity/permission/appops. It runs in a private mount namespace with
# Halium's /system and APEXes (halium-minimedia.sh); the rootfs (for unshare) comes up
# after this hook, hence the background wait.
setprop ctl.stop cameraserver
(
    i=0
    while [ ! -x /halium/merged/usr/bin/unshare ] && [ $i -lt 60 ]; do sleep 1; i=$((i + 1)); done
    sh "$D/nsrun.sh" "$D/halium-minimedia.sh"
) >/dev/null 2>&1 </dev/null &

# USB file transfer: umtprd on Android's ffs.mtp serving the Ubuntu home (mtp-on.sh
# waits for the container's /home itself).
(sh "$D/mtp-on.sh" >/dev/null 2>&1 </dev/null &)
# Re-plugging the cable in Ubuntu mode could leave USB dead (no system_server to redo the gadget)
(setsid sh "$D/usb-watch.sh" >/dev/null 2>&1 </dev/null &)

# Live Ubuntu <-> Android UI switch without rebooting (Ubuntu "Android" app /
# hold both volume keys in Android).
(sh "$D/x669c-switchd.sh" >/dev/null 2>&1 </dev/null &)

# Android's Wi-Fi was turned off cleanly by the stop-android-ui wrapper
# (android-wifi-off.sh); power the chip back on for Ubuntu if that removed wlan0.
setprop ctl.stop wpa_supplicant
[ -e /sys/class/net/wlan0 ] || { [ -e /dev/wmtWifi ] && echo 1 > /dev/wmtWifi; }

# pid_max: Ubuntu's systemd raises it to 4194304 (sysctl.d/50-pid-max.conf, overridden in
# the container now). 32-bit bionic can't store a pid/tid above 65535 in a mutex: once
# pids pass that, 32-bit Android services (OMX video codecs, modem, mediaserver…) abort
# or deadlock on their next new thread. Keep Android's default.
echo 32768 > /proc/sys/kernel/pid_max

# Without USER_NS, Android's and Ubuntu's root processes share one uid-0 inotify quota
# (128 instances); it ran out, and systemd path units / inotify watchers silently stopped
# firing. Raise it.
echo 1024 > /proc/sys/fs/inotify/max_user_instances
echo 524288 > /proc/sys/fs/inotify/max_user_watches

# CPU frequency: with Android's framework stopped, both clusters sit on the "powersave"
# governor (big cores pinned at 900 MHz, little at 400 MHz) and apps open very slowly.
# schedutil ramps up under load and back down when idle. Ubuntu's ondemand.service put
# them back on powersave after boot (masked in the container now); keep checking anyway,
# since MTK's power HAL also touches cpufreq on screen on/off.
( while :; do
    for p in /sys/devices/system/cpu/cpufreq/policy*; do
        [ "$(cat "$p/scaling_governor")" = schedutil ] || echo schedutil > "$p/scaling_governor"
    done
    [ "$(cat /proc/sys/kernel/pid_max)" -le 32768 ] || echo 32768 > /proc/sys/kernel/pid_max
    # Hardware video decoding (gst-droid -> droidmedia -> MediaCodecList) waits forever
    # for the software Codec2 store if it is declared but stopped.
    [ "$(getprop init.svc.media.swcodec)" = running ] || setprop ctl.start media.swcodec
    # MTK wlan driver logs per-second INFO stats; keep only EVENT/STATE/WARN/ERROR (resets on wlan reload)
    grep -q "0x2f" /proc/net/wlan/dbgLevel 2>/dev/null && echo 0xff:0x0f > /proc/net/wlan/dbgLevel
    sleep 20
  done ) </dev/null >/dev/null 2>&1 &
