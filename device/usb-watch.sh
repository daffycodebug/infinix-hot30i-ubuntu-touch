#!/system/bin/sh
# X669C: USB watchdog for Ubuntu mode, started by pre-pivot.sh.
# After unplugging and replugging the cable in Ubuntu mode the phone sometimes never
# showed up on the PC again (no adb, no MTP). In Android, system_server's
# UsbDeviceManager re-applies the gadget config after a reconnect; in Ubuntu mode it
# isn't running. When the cable is in a PC port (usb online = SDP/CDP) but the gadget
# hasn't reached "configured" for ~16 s:
#   1. software replug: musb cmode 0 -> 1
#   2. rebuild the gadget: mtp-on.sh (sys.usb.config none -> mtp,adb)
# If a replug into the PC is detected as a wall charger (ac online, usb offline) the
# data side never starts at all (the PC sees nothing): one software replug 6 s after
# such a plug-in. Every state change is logged to usb-watch.log so a failure can be traced.
D=/data/ubuntu-gsi
L=$D/usb-watch.log
CG=/sys/fs/cgroup/uid_0/x669c-usbwatch
mkdir -p $CG 2>/dev/null && echo $$ > $CG/cgroup.procs 2>/dev/null
CM=/sys/devices/platform/mt_usb/musb-hdrc/cmode
UDCST=/sys/class/udc/musb-hdrc/state
C=/config/usb_gadget/g1

log() {
    [ "$(stat -c %s $L 2>/dev/null || echo 0)" -gt 262144 ] && mv -f $L $L.old
    echo "$(date '+%m-%d %T') $*" >> $L
}

# mtp-on.sh is mid-switch (it logs each run; its umtprd launcher subshell keeps the
# same command line alive, so pgrep can't tell)
mtp_on_busy() {
    t=$(stat -c %Y /data/local/tmp/mtp-on.log 2>/dev/null || echo 0)
    [ $(( $(date +%s) - t )) -lt 30 ]
}

prev=""; bad=0; step=0; fails=0; acn=0; prevac=0
log "start (pid $$)"
while :; do
    mode=$(cat $D/switch/mode 2>/dev/null)
    vbus=$(cat /sys/class/power_supply/usb/online 2>/dev/null)
    ac=$(cat /sys/class/power_supply/ac/online 2>/dev/null)
    ctype=$(sed -n 's/.*\[\(.*\)\].*/\1/p' /sys/class/power_supply/mtk_charger_type/usb_type 2>/dev/null)
    st=$(cat $UDCST 2>/dev/null)
    cur="mode=$mode vbus=$vbus ac=$ac type=$ctype udc=[$(cat $C/UDC 2>/dev/null)] state=$st cfg=$(getprop sys.usb.state)"
    if [ "$cur" != "$prev" ]; then
        log "$cur"
        prev="$cur"
    fi

    if [ "$mode" = ubuntu ] && [ "$vbus" = 1 ] && [ "$st" != configured ] && [ "$st" != suspended ] \
            && ! mtp_on_busy; then
        bad=$((bad + 1))
    else
        [ "$st" = configured ] && { [ $step -gt 0 ] && log "recovered after step $step"; step=0; fails=0; }
        bad=0
    fi

    # plugged in and detected as a wall charger: try one software replug
    if [ "$ac" = 1 ] && [ "$prevac" != 1 ]; then acn=0; fi
    prevac=$ac
    if [ "$mode" = ubuntu ] && [ "$ac" = 1 ] && [ "$vbus" != 1 ]; then
        acn=$((acn + 1))
        if [ $acn -eq 3 ]; then
            log "plugged in as charger ($ctype), software replug once"
            echo 0 > $CM; sleep 2; echo 1 > $CM
        fi
    fi

    if [ $bad -ge 8 ]; then
        bad=0
        step=$((step + 1))
        log "not configured for 16s, recovery step $step"
        dmesg | grep -i -E "musb|mt_usb|usb20|gadget|ffs|udc|vbus|typec" | tail -20 >> $L
        case $step in
            1) echo 0 > $CM; sleep 2; echo 1 > $CM ;;
            2) sh $D/mtp-on.sh ;;
            *) fails=$((fails + 1)); step=0
               # host port without a host (PC off/asleep) looks the same: back off
               [ $fails -ge 3 ] && { log "giving up for 5 min"; sleep 300; fails=0; } ;;
        esac
    fi
    sleep 2
done
