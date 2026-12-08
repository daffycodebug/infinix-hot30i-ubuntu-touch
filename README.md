# Ubuntu Touch for Infinix Hot 30i (X669C)

Unofficial Ubuntu Touch 20.04 (Lomiri) for the **Infinix Hot 30i X669C** (MediaTek Helio G37 / MT6765).
It runs as a container on a PHH Android 12.1 GSI with the phone's stock kernel and vendor
partition, so the phone's own drivers are used. You can switch between Ubuntu and Android
without rebooting.

> **Everything on the phone is erased during installation.** Back up first.

## What works (tested)

Display (90 Hz), touch, Wi-Fi, audio, Bluetooth (including headsets), camera, flashlight,
sensors (rotation, proximity, light), hardware video decoding, USB file transfer (MTP) and
adb, OpenStore apps, welcome wizard (language, Wi-Fi, time zone, lock screen), live switch to
Android and back.

Included apps: the usual Ubuntu Touch apps, OpenStore, MyTube (YouTube client).

**Not tested yet:** calls, SMS and mobile data (the modem and IMEIs are detected, but no SIM
was tried); fingerprint (enrollment reaches the sensor, the full flow is not confirmed).

**Known issues:** desktop (X11) apps run but have no on-screen keyboard; some texts stay in
English in other languages; MyTube's menus are Turkish only; Bluetooth needs the exact
stock kernel of firmware 240314V613.

## Requirements

- Infinix Hot 30i **X669C** on stock firmware **240314V613** (Android 12)
- Unlocked bootloader
- A PC with `fastboot` ([Android platform-tools](https://developer.android.com/tools/releases/platform-tools))

## Install

1. Download **all files** of the [latest release](../../releases/latest) into one folder
   (the system image comes in two parts because of GitHub's 2 GB file limit; the
   installer joins and checks them).
2. Windows: run `install.bat`. Linux/macOS: `sh install.sh`.

Manual steps:

```
(bootloader)  fastboot --disable-verity --disable-verification flash vbmeta vbmeta-disabled.img
              fastboot -w                 # here: fastbootd on this phone can't see userdata
              fastboot reboot fastboot
(fastbootd)   fastboot delete-logical-partition product_a
              fastboot flash system x669c-ubuntu-touch-system.img
              fastboot reboot
```

The first boot takes about 5 minutes: Android starts, the screen stays black while Ubuntu
is unpacked to the data partition (only once), then the welcome wizard opens.

## Using it

- User `phablet`, no password (swipe lock screen). Set a passcode in System Settings >
  Security; it also becomes the sudo password.
- Storage: Ubuntu's files live in `/data/ubuntu-gsi/uhl_overlay.img`, up to 40 GB (only the
  used space is taken; 6 GB of the data partition stays free for Android).
- Ubuntu → Android: the "Android" app. Android → Ubuntu: the "Ubuntu" app, or hold both
  volume keys for 2 seconds.
- Root shell from a PC: `adb root; adb shell` (the GSI is a userdebug build).

## Troubleshooting

- Stuck on the Android screen after 10 minutes: `adb shell logcat -s ubuntu-gsi-launcher`
- Boot plain Android once: `adb shell setprop persist.ubuntu_gsi.enable 0` and reboot (set it
  back to `1` for Ubuntu).
- "Not enough space" while flashing: also `fastboot delete-logical-partition product_b`.
- Back to stock: flash the stock firmware (super, vbmeta) with SP Flash Tool or fastboot.

## How the image is made

The system image is the zerofrip Ubuntu Touch GSI (PHH Android 12.1 base) with:

- `build/ubuntu-gsi-launcher` – the GSI launcher, patched: unpacks the gzipped Ubuntu rootfs
  from `/system` on first boot, checks its hash once instead of every boot, installs the
  device files below, creates a sparse overlay image of up to 40 GB, fixes the overlay
  root's permissions on fresh installs.
- `device/` – device files copied to `/data/ubuntu-gsi` (pre-pivot hook, SELinux rules,
  Bluetooth module, MTP, USB watchdog, Android↔Ubuntu switch daemon).
- A new `rootfs.erofs`: the Ubuntu system as it runs on the developer's phone, cleaned of all
  personal and per-device data by `build/clean.sh` and verified file by file.

`build/rebuild.sh` runs the whole process on a rooted X669C running this system
(`stage.sh` → `clean.sh` → `mkerofs.sh` → `sysimg.sh`); it stops NetworkManager during the
build and refuses to finish if network, Bluetooth or account data is left in the image.

## Sources of device-specific binaries

| Binary | Source |
|---|---|
| `hci_vhci.ko` | `src/hci_vhci/` – Linux `drivers/bluetooth/hci_vhci.c` (ACK android-4.19, ASB-2021-06-05) with `x669c.patch`, built against the stock kernel config with MediaTek's `struct module` layout |
| `umtprd` | `src/umtp/` – uMTP-Responder 1.8.1 (GPL-3.0) with a lock-file fallback (no POSIX message queues in this kernel) |
| Xwayland shim | `src/xwlfix/` |
| Flashlight daemon | `src/torchd/` |
| "Ubuntu" Android app | `src/ubuntuswitch/` |
| `magiskpolicy` | unmodified, from [Magisk](https://github.com/topjohnwu/Magisk) v31.1 (GPL-3.0) |

## Credits

[UBports](https://ubports.com) (Ubuntu Touch, Lomiri),
[zerofrip/Ubuntu_Touch_AIDL_GSI](https://github.com/zerofrip/Ubuntu_Touch_AIDL_GSI) (Apache-2.0),
[phhusson](https://github.com/phhusson) (PHH Treble GSI), Halium, libhybris, Magisk,
uMTP-Responder, yt-dlp, Deno.

Scripts and patches in this repository: Apache-2.0 (see `LICENSE`), except `src/umtp`
(GPL-3.0) and `src/hci_vhci` (GPL-2.0, Linux kernel).

---

## Türkçe

Infinix Hot 30i (X669C) için resmi olmayan Ubuntu Touch 20.04. **Telefondaki her şey silinir.**

Gerekenler: kilidi açık bootloader, stok yazılım 240314V613, bilgisayarda fastboot.

Kurulum: [son sürümdeki](../../releases/latest) **bütün dosyaları** aynı klasöre indirin,
Windows'ta `install.bat`'ı çalıştırın. İlk açılış yaklaşık 5 dakika sürer (ekran bir süre
siyah kalır, normaldir). Hoş geldin sihirbazında dili Türkçe seçebilirsiniz.

Kullanıcı `phablet`, şifre yok (kilit ekranı kaydırarak açılır). Şifre: Sistem Ayarları >
Güvenlik. Ubuntu'ya en fazla 40 GB yer ayrılır. Android'e geçiş: "Android" uygulaması;
Ubuntu'ya dönüş: "Ubuntu" uygulaması ya da iki ses tuşuna 2 saniye basılı tutmak.
