#!/system/bin/sh
# X669C: USB file transfer (MTP) for Ubuntu Touch, run by pre-pivot.sh at boot and by
# x669c-switchd on switching back to Ubuntu.
# - umtprd (FunctionFS /dev/usb-ffs/mtp, needs this Android mount namespace) serves the
#   Ubuntu home folder as phablet. Patched: no POSIX mqueue in this kernel.
# - The gadget comes up through MTK's own "mtp,adb" init rule, which only waits for
#   vendor.usb.ffs.mtp.ready (normally set by Android's MtpServer).
# - Vendor id 0x18D1 (Google) with MTK's pid 0x201D: a universal ADB driver on the PC
#   claims interface 0 of 0E8D:201D as ADB too; 18D1:201D only has MI_01 = ADB there,
#   so Windows uses its own MTP driver for interface 0.
# - Runs in its own cgroup: Android kills adbd's whole process group on USB changes.
D=/data/ubuntu-gsi
C=/config/usb_gadget/g1
G=/sys/fs/cgroup/uid_0/x669c-mtp
mkdir -p $G 2>/dev/null && echo $$ > $G/cgroup.procs 2>/dev/null
exec >>/data/local/tmp/mtp-on.log 2>&1
echo "== $(date +%T) mtp-on"
i=0; while [ ! -d /halium/merged/home/phablet ] && [ $i -lt 120 ]; do sleep 1; i=$((i+1)); done
# the PC shows this phone's own serial number
SER=$(getprop ro.serialno); [ -n "$SER" ] || SER=$(getprop ro.boot.serialno)
sed "s/@SERIAL@/${SER:-0123456789ABCDEF}/" "$D/umtprd.conf" > "$D/umtprd.run.conf"
pgrep -x umtprd >/dev/null || "$D/umtprd" -conf "$D/umtprd.run.conf" >/data/local/tmp/umtprd.log 2>&1 &
i=0; while [ ! -e /dev/usb-ffs/mtp/ep1 ] && [ $i -lt 20 ]; do sleep 0.5; i=$((i+1)); done
[ -e /dev/usb-ffs/mtp/ep1 ] || { echo "umtprd did not open ffs.mtp"; exit 1; }
state() { cat /sys/class/udc/musb-hdrc/state; }
if [ "$(getprop sys.usb.config)" = mtp,adb ] && [ "$(cat $C/idVendor)" = 0x18d1 ] && [ "$(state)" = configured ]; then
    echo "already on"; exit 0
fi
setprop vendor.usb.ffs.mtp.ready 1
setprop sys.usb.config none
sleep 2
echo 0x18D1 > $C/idVendor
setprop sys.usb.config mtp,adb
for i in 1 2 3 4 5 6 7 8 9 10; do
    sleep 2
    [ "$(state)" = configured ] && [ "$(getprop sys.usb.state)" = mtp,adb ] && { echo "on: $(cat $C/idVendor):$(cat $C/idProduct)"; exit 0; }
done
echo "gadget not configured ($(state)), back to adb"
pkill -x umtprd
setprop vendor.usb.ffs.mtp.ready 0
setprop sys.usb.config none; sleep 2
echo 0x0E8D > $C/idVendor
setprop sys.usb.config adb
