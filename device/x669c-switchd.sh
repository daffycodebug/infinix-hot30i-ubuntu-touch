#!/system/bin/sh
# /data/ubuntu-gsi/x669c-switchd.sh — X669C live switch between Ubuntu (Lomiri) and the
# PHH Android 12 UI, without rebooting. Started from pre-pivot.sh; runs as root in
# Android's namespaces. The Ubuntu container (systemd and its basic services) keeps
# running in both modes; only the side that owns display/audio/camera/modem/Wi-Fi changes.
# Requests are one word sent to 127.0.0.1:47777 (Ubuntu shares Android's network
# namespace, so both sides can reach it):
#   "android": the Ubuntu "Android" app, via the container's x669c-switch-android unit.
#   "ubuntu":  the Android "Ubuntu" app (com.x669c.ubuntuswitch).
#   "reboot"/"poweroff": Ubuntu is shutting down (x669c-android-power.service).
#   Android -> Ubuntu also: hold Volume Up + Volume Down for 2 seconds.
# (toybox inotifyd did not deliver events reliably here, hence the socket.)
D=/data/ubuntu-gsi
Q=$D/switch
KEYS=/dev/input/event0      # mtk-kpd (volume keys)

# Container services that use hardware the Android framework also wants. lightdm takes
# Lomiri/Mir (HWC, input) down with it; user@32011 holds PulseAudio (in-process audio HAL).
UBUNTU_HW="lightdm user@32011 ofono NetworkManager wpa_supplicant wifi-periodic-rescan
    repowerd repowerd-backlight-bridge hfd-service biometryd bluetooth"
# Android services ubuntu-gsi-stop-android-ui and pre-pivot.sh stop for Ubuntu.
ANDROID_HW="vendor.audio-hal audioserver cameraserver mediaserver media.swcodec statsd
    surfaceflinger"

log() { /system/bin/log -t x669c-switchd "$*"; }

# Android's Wi-Fi HAL powers the chip off when Wi-Fi is disabled; MTK's WMT char device
# powers it back on. Only when wlan0 is gone: re-powering a live chip is suspected of
# the hang seen on an early Android -> Ubuntu switch.
wifi_power_on() {
    [ -e /sys/class/net/wlan0 ] || { [ -e /dev/wmtWifi ] && echo 1 > /dev/wmtWifi; }
}

container_pid() {
    for p in $(pidof systemd); do
        grep -qE '^NSpid:.*[[:space:]]1$' /proc/$p/status 2>/dev/null && { echo $p; return; }
    done
}

in_ubuntu() {
    nsenter -t "$(container_pid)" -m -p -- chroot /halium/merged /bin/sh -c \
        "PATH=/usr/sbin:/usr/bin:/sbin:/bin; $1"
}

to_android() {
    log "switching to Android"
    echo switching > $Q/mode
    in_ubuntu "systemctl stop lightdm; systemctl stop user@32011; systemctl stop $(echo $UBUNTU_HW)"
    pkill -f ubuntu-gsi-nvt-keepalive
    pkill -x minimediaservice
    setprop persist.sys.boot.disable_zygote 0
    for s in $ANDROID_HW; do setprop ctl.start $s; done
    # Hand MTP back to Android's MtpServer (mtp-on.sh ran umtprd on ffs.mtp under
    # Google's vendor id), then re-apply Android's USB gadget config from scratch.
    pkill -x umtprd
    setprop vendor.usb.ffs.mtp.ready 0
    setprop sys.usb.config none
    echo 0x0E8D > /config/usb_gadget/g1/idVendor
    sleep 1
    setprop sys.usb.config "$(getprop persist.sys.usb.config)"
    setprop ctl.start zygote
    setprop ctl.start zygote_secondary
    i=0
    # minimediaservice stubs 'activity'; 'window' only comes from system_server.
    while ! service check window 2>/dev/null | grep -q ': found' && [ $i -lt 60 ]; do
        sleep 1; i=$((i + 1))
    done
    sleep 5
    # Undo the Ubuntu-side "screen always on" (NVT keepalive / touch prep).
    svc power stayon false
    settings put system screen_off_timeout 60000
    input keyevent 224
    # Android's Wi-Fi is deliberately left off: once Android's Wi-Fi stack has run, the
    # MTK driver rejects Ubuntu's scans (EBUSY) until the next reboot, and nothing tried
    # (WMT 0/1/S, iw scan abort, p2p0 back to managed) clears it. Turn it on by hand in
    # Android if needed.
    rm -f $Q/android-wifi
    echo android > $Q/mode
    log "Android up after ${i}s"
}

to_ubuntu() {
    log "switching to Ubuntu"
    echo switching > $Q/mode
    # Wi-Fi first, while system_server is still up (the stop-android-ui wrapper does
    # this too when it is bound; a second run is a no-op).
    sh $D/android-wifi-off.sh
    /system/bin/ubuntu-gsi-stop-android-ui
    setprop ctl.stop vendor.audio-hal
    wifi_power_on
    (sh $D/nsrun.sh $D/halium-minimedia.sh >/dev/null 2>&1 </dev/null &)
    /system/bin/ubuntu-gsi-touch-prep.sh auto_finish >/dev/null 2>&1
    # Android's power HAL leaves "powersave" behind (see pre-pivot.sh).
    for p in /sys/devices/system/cpu/cpufreq/policy*; do
        echo schedutil > "$p/scaling_governor"
    done
    in_ubuntu "systemctl start $(echo $UBUNTU_HW | sed 's/lightdm//; s/user@32011//'); systemctl start lightdm"
    (sh $D/mtp-on.sh </dev/null >/dev/null 2>&1 &)
    echo ubuntu > $Q/mode
    log "Ubuntu started"
}

# Ubuntu's reboot/power-off only ends the container (systemd's reboot() inside a PID
# namespace just exits it), leaving a black screen; finish the job for the whole phone
# once the container is gone. Requested by x669c-android-power.service in the container.
power() {
    log "Ubuntu asked for $1"
    i=0
    while [ -n "$(container_pid)" ] && [ $i -lt 30 ]; do sleep 1; i=$((i + 1)); done
    sync
    setprop sys.powerctl "$1"
}

# One switch at a time; requests that arrive while switching are dropped.
switch() {
    mkdir $Q/lock 2>/dev/null || return 0
    case "$1:$(cat $Q/mode)" in
        android:ubuntu) to_android ;;
        ubuntu:android) to_ubuntu ;;
    esac
    rmdir $Q/lock
}

grep -q x669c-switchd "/proc/$(cat $Q/pid 2>/dev/null)/cmdline" 2>/dev/null && exit 0
mkdir -p $Q
echo $$ > $Q/pid
echo ubuntu > $Q/mode
rm -rf $Q/lock $Q/to-android

# Switch requests from either side; the switch runs in the background so the
# listener is back at once (switch() drops requests while one is in progress).
while :; do
    req=$(nc -l -s 127.0.0.1 -p 47777 </dev/null 2>/dev/null) || { sleep 5; continue; }
    case "$req" in
        android*) switch android & ;;
        ubuntu*)  switch ubuntu & ;;
        reboot*)   power reboot & ;;
        poweroff*) power shutdown & ;;
    esac
done &

# Android -> Ubuntu: Volume Up + Volume Down held together for 2 seconds.
up=0 down=0
getevent -l $KEYS | while read -r line; do
    case "$line" in
        *KEY_VOLUMEUP*DOWN*)   up=1 ;;
        *KEY_VOLUMEUP*UP*)     up=0 ;;
        *KEY_VOLUMEDOWN*DOWN*) down=1 ;;
        *KEY_VOLUMEDOWN*UP*)   down=0 ;;
        *) continue ;;
    esac
    if [ $up = 1 ] && [ $down = 1 ]; then
        touch $Q/combo
        (sleep 2; [ -f $Q/combo ] && [ "$(cat $Q/mode)" = android ] && switch ubuntu) &
    else
        rm -f $Q/combo
    fi
done
