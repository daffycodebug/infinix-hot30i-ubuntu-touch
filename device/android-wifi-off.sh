#!/system/bin/sh
# /data/ubuntu-gsi/android-wifi-off.sh — X669C. Turn Android's Wi-Fi off cleanly while
# system_server is still up, before Ubuntu takes the chip. Killing system_server with
# Wi-Fi on leaves the MTK driver busy (ap0 up, every Ubuntu scan fails with EBUSY).
# Remembers the state so the live switch back to Android can turn it on again.
# Run by the stop-android-ui wrapper (boot) and by x669c-switchd.sh (live switch).
Q=/data/ubuntu-gsi/switch
mkdir -p $Q
case "$(timeout 10 settings get global wifi_on 2>/dev/null)" in
    1|2)
        echo on > $Q/android-wifi
        timeout 10 cmd wifi set-wifi-enabled disabled
        timeout 10 settings put global wifi_on 0
        i=0
        while [ "$(getprop init.svc.wpa_supplicant)" = running ] && [ $i -lt 10 ]; do
            sleep 1; i=$((i + 1))
        done
        # SettingsProvider writes wifi_on to disk a moment later; system_server is about
        # to be killed, and without this Android turns Wi-Fi back on at every boot.
        sleep 3
        ;;
esac
setprop ctl.stop wpa_supplicant
