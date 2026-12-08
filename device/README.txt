X669C Ubuntu Touch — device files

Infinix Hot 30i (X669C) port of Ubuntu Touch 20.04 (Lomiri) as a GSI container on PHH
Android 12.1. This directory is copied to /data/ubuntu-gsi by /system/bin/ubuntu-gsi-launcher
on first boot (and again when the version file changes):

  files/pre-pivot.sh          device hook run right before Ubuntu's systemd starts
  files/ubuntu.rule           SELinux rules applied live with magiskpolicy
  files/hci_vhci.ko           Bluetooth virtual HCI module for the stock 4.19 kernel
  files/umtprd, mtp-on.sh     USB file transfer (MTP) in Ubuntu mode
  files/usb-watch.sh          brings USB back after the cable is re-plugged
  files/x669c-switchd.sh      live switch between Ubuntu and Android
  android-rootfs.img.gz       Halium 12 system image used by libhybris
  ubuntu-gsi-stop-android-ui.orig  the GSI's original stop script (wrapped in /system/bin)

Sources of the patched/built parts are inside Ubuntu in /usr/local/src/x669c/.
