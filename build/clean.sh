#!/bin/bash
# X669C shareable image, step 2: runs chrooted in the staged copy. Removes personal and
# per-device state and sets neutral defaults (English, UTC, no account, no passcode).
set -u
umask 022
cd /
keep=/tmp/x669c-keep; mkdir -p $keep
cp /home/phablet/.config/terminal.ubports/terminal.ubports.conf $keep/ 2>/dev/null

# home: a fresh one from /etc/skel plus the terminal fix (scroll / arrow-key swipes)
rm -rf /home/phablet
mkdir -p /home/phablet
cp -a /etc/skel/. /home/phablet/
cat >> /home/phablet/.bashrc <<'B'

# Claude Code (if installed): this looks like Android to it and it tries /data/local/tmp (no access)
export CLAUDE_CODE_TMPDIR=/tmp
B
mkdir -p /home/phablet/Documents /home/phablet/Downloads /home/phablet/Music \
         /home/phablet/Pictures/Screenshots /home/phablet/Videos /home/phablet/.config/terminal.ubports
[ -f $keep/terminal.ubports.conf ] && cp $keep/terminal.ubports.conf /home/phablet/.config/terminal.ubports/
chown -R 32011:32011 /home/phablet
chmod 755 /home/phablet

# root's home: only the skeleton
rm -rf /root
mkdir -m 700 /root
cp /etc/skel/.bashrc /etc/skel/.profile /root/

# accounts: no password, so the lock screen is a plain swipe (a passcode can be set in
# System Settings > Security). pam_unix "nullok_secure" only allows empty passwords on
# ttys listed in /etc/securetty, which lightdm's session is not.
passwd -d phablet
sed -i 's/pam_unix.so nullok_secure try_first_pass/pam_unix.so nullok try_first_pass/' /etc/pam.d/common-auth
cp -p /etc/shadow /etc/shadow-; cp -p /etc/gshadow /etc/gshadow-
cp -p /etc/passwd /etc/passwd-; cp -p /etc/group /etc/group-
rm -f /var/lib/AccountsService/users/phablet /var/lib/AccountsService/icons/*

# network, Bluetooth, SIM, location, power history
rm -rf /etc/NetworkManager/system-connections/* /var/lib/NetworkManager/* \
       /var/lib/bluetooth/* /var/lib/ofono/* /var/lib/upower/* /var/lib/dhcp/*.leases \
       /var/lib/lomiri-location-service/config.ini /var/lib/geoclue/* /var/lib/usermetrics/*
# greeter user's state (caches, screenshots)
rm -rf /var/lib/lightdm/* /var/lib/lightdm/.[!.]* /var/lib/lightdm-data/*

# logs, crash reports, temp files, package caches, systemd per-machine state
find /var/log -type f -delete
rm -rf /var/log/journal/* /var/crash/* /var/lib/apport/coredump/* \
       /tmp/* /tmp/.[!.]* /var/tmp/* /var/tmp/.[!.]* \
       /var/lib/systemd/random-seed /var/lib/systemd/coredump/* /var/lib/systemd/pstore/* /var/lib/PackageKit/*
rm -rf /var/cache/apt/archives/*.deb /var/cache/apt/archives/partial/* /var/cache/apt/*.bin
rm -rf /var/lib/apt/lists/*; mkdir -p /var/lib/apt/lists/partial
rm -rf /opt/mytube-test
# stray files from processes that ran with HOME=/
rm -rf /Pictures /.cache /.config /.local

# language / time: English and UTC by default; Turkish stays installed and selectable
printf 'LANG=en_US.UTF-8\n' > /etc/default/locale
ln -sf /usr/share/zoneinfo/Etc/UTC /etc/localtime
echo Etc/UTC > /etc/timezone

# per-user defaults that used to live in phablet's dconf: keyboard bar in the terminal
# (the touchscreen counts as a keyboard), English + Turkish keyboards
cat > /usr/share/glib-2.0/schemas/99_x669c.gschema.override <<'S'
[com.lomiri.Shell]
always-show-osk=true

[com.lomiri.keyboard.maliit]
enabled-languages=['en', 'tr', 'emoji']
active-language='en'
S
glib-compile-schemas /usr/share/glib-2.0/schemas

# no edge-swipe tutorial (white "swipe from the top/left" screens) for new users
# (both interfaces: on first login a session-migration script copies the old Unity values over)
python3 - /usr/share/dbus-1/interfaces/com.lomiri.shell.AccountsService.xml \
          /usr/share/dbus-1/interfaces/com.canonical.unity.AccountsService.xml <<'P'
import re, sys
for p in sys.argv[1:]:
  s = open(p).read()
  s = re.sub(r'(name="DemoEdges2" type="b" access="readwrite">\s*<annotation name="org.freedesktop.Accounts.DefaultValue" value=")true', r'\1false', s)
  s = re.sub(r'(name="DemoEdgesCompleted" type="as" access="readwrite">\s*<annotation name="org.freedesktop.Accounts.DefaultValue" value=")\[\]', r"\1['left', 'top', 'left-drawer', 'right']", s)
  open(p, 'w').write(s)
P
rm -f /usr/share/x669c-backup-AccountsService.xml /etc/pam.d/common-auth.before-swipe

# first-run wizard: stand-in for the missing system-image update plugin
# Lomiri's first-run wizard (welcome/language, keyboard, Wi-Fi, time zone, passcode) imports
# Lomiri.SystemSettings.Update for its system-image update check; that plugin isn't installed
# (no system-image service on this GSI), so the whole wizard failed to load and new users
# got an empty home screen. Stand-in: an update service that never finds an update.
D=/usr/lib/aarch64-linux-gnu/qt5/qml/Lomiri/SystemSettings/Update
mkdir -p $D
cat > $D/qmldir <<'Q'
module Lomiri.SystemSettings.Update
singleton SystemImage 1.0 SystemImage.qml
Q
cat > $D/SystemImage.qml <<'Q'
// X669C: no system-image updates on this GSI build (see qmldir).
pragma Singleton
import QtQuick 2.12

QtObject {
    property bool checkingForUpdates: false
    property bool updateAvailable: false
    property bool updateDownloaded: false
    property string targetBuildNumber: ""
    signal updateDownloaded()
    signal updateAvailableStatus()
    function checkForUpdate() {}
    function applyUpdate() {}
    function downloadUpdate() {}
}
Q
chmod 755 $D; chmod 644 $D/*

# firstboot.sh runs on every boot and regenerated all locales each time (~90 s); on the first
# boot the welcome wizard read the language list while locale-archive was half rewritten and
# showed no languages. Only regenerate when a locale enabled in /etc/locale.gen is missing.
python3 - /usr/lib/ubuntu-gsi/firstboot.sh <<'P'
import sys
p = sys.argv[1]; s = open(p).read()
old = """    sed -i 's/# en_US.UTF-8/en_US.UTF-8/' /etc/locale.gen
    locale-gen 2>/dev/null || true
"""
new = """    sed -i 's/# en_US.UTF-8/en_US.UTF-8/' /etc/locale.gen
    # x669c: only when a locale from locale.gen is missing (this runs on every boot, and a
    # regeneration racing the welcome wizard left it with an empty language list)
    _have=$(locale -a 2>/dev/null | tr 'A-Z' 'a-z' | sed 's/utf-8/utf8/')
    _need=0
    for _l in $(grep -E '^[a-zA-Z]' /etc/locale.gen | awk '{print $1}' | tr 'A-Z' 'a-z' | sed 's/utf-8/utf8/'); do
        echo "$_have" | grep -qx "$_l" || _need=1
    done
    [ "$_need" = 1 ] && { locale-gen 2>/dev/null || true; }
"""
if old in s:
    s = s.replace(old, new); open(p, 'w').write(s); print("firstboot.sh: locale-gen guarded")
elif "only when a locale from locale.gen is missing" in s:
    print("firstboot.sh: already guarded")
else:
    print("firstboot.sh: PATTERN NOT FOUND"); sys.exit(1)
P

# On a busy first boot lightdm's autologin session started before the user's D-Bus socket
# existed; dbus-update-activation-environment / run-systemd-session failed, the session
# exited after a few seconds and lightdm fell back to the greeter (password prompt, wrong
# scale). Wait for the bus in lightdm's session wrapper.
python3 - /usr/sbin/ubuntu-touch-lightdm-session <<'P'
import sys, os, shutil
p = sys.argv[1]; s = open(p).read()
mark = "# x669c: wait for the user's D-Bus socket"
if mark in s:
    print("session wrapper: already patched"); sys.exit(0)
if not os.path.exists(p + ".x669c-orig"):
    shutil.copy2(p, p + ".x669c-orig")
old = "if [ -n \"$MIR_SOCKET\" ]"
assert s.count(old) == 1, "pattern"
new = mark + """ (up to 30 s; first boot is slow)
_bus="${XDG_RUNTIME_DIR:-/run/user/$(id -u)}/bus"
_i=0
while [ ! -S "$_bus" ] && [ $_i -lt 60 ]; do sleep 0.5; _i=$((_i + 1)); done

""" + old
s = s.replace(old, new, 1)
open(p, "w").write(s); print("session wrapper: patched")
P

# The GSI's ubuntu-gsi-firstboot (runs on every boot, ~16 s) reconfigures and reloads
# services; an autologin session started during it was torn down (password greeter at the
# wrong scale on first boot). Start the display manager after it.
mkdir -p /etc/systemd/system/lightdm.service.d
cat > /etc/systemd/system/lightdm.service.d/x669c-after-firstboot.conf <<'U'
[Unit]
After=ubuntu-gsi-firstboot.service
U

echo "image-version: $(cat /etc/x669c-release 2>/dev/null)"
echo cleaned
