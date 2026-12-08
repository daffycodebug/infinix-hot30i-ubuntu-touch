@echo off
rem Ubuntu Touch for Infinix Hot 30i (X669C) - installer for Windows
rem Needs: unlocked bootloader, stock firmware X669C-H6122 240314V613 (Android 12),
rem         fastboot (Android platform-tools) in PATH or in a platform-tools folder here.
setlocal
cd /d "%~dp0"
set FB=fastboot
where fastboot >nul 2>nul || set FB=%~dp0platform-tools\fastboot.exe
"%FB%" --version >nul 2>nul || (echo fastboot not found. Put platform-tools next to this file or in PATH. & pause & exit /b 1)

rem The GitHub release ships the image in parts (2 GB asset limit): join them once.
set IMG=x669c-ubuntu-touch-system.img
set IMG_SHA256=d573ede71edd0c7eca25b0b0c67557689f2fa791fcc181f4bd40de264fa1461b
if not exist %IMG% if exist %IMG%.part1 (
    echo Joining %IMG% from its parts...
    copy /b %IMG%.part1+%IMG%.part2 %IMG% >nul || (echo Joining failed. & pause & exit /b 1)
)
if not exist %IMG% (echo %IMG% not found. Download all release files into this folder. & pause & exit /b 1)
echo Checking the image (takes a minute)...
certutil -hashfile %IMG% SHA256 | findstr /i "%IMG_SHA256%" >nul || (echo The image is damaged or incomplete: download it again. & del %IMG% & pause & exit /b 1)

echo.
echo  Ubuntu Touch for Infinix Hot 30i (X669C)
echo  ----------------------------------------
echo  THIS ERASES EVERYTHING ON THE PHONE (apps, photos, accounts).
echo  Requirements: unlocked bootloader, stock firmware 240314V613 (Android 12).
echo.
choice /M "Continue"
if errorlevel 2 exit /b 1

echo.
echo 1/4 Turn the phone off, hold Volume Up + Power, choose "Fastboot" (or run: adb reboot bootloader).
echo     Waiting for the phone in bootloader mode...
"%FB%" devices
"%FB%" getvar current-slot
echo.
echo 2/4 Disabling verified boot (vbmeta) and erasing user data...
"%FB%" --disable-verity --disable-verification flash vbmeta vbmeta-disabled.img || goto fail
rem The wipe has to happen here: fastbootd on this phone can't see userdata.
"%FB%" -w || goto fail

echo 3/4 Rebooting to fastbootd and writing the system image (takes a few minutes)...
"%FB%" reboot fastboot || goto fail
"%FB%" snapshot-update cancel >nul 2>nul
"%FB%" delete-logical-partition product_a >nul 2>nul
"%FB%" delete-logical-partition product_b >nul 2>nul
"%FB%" flash system x669c-ubuntu-touch-system.img || goto fail

echo 4/4 Rebooting...
"%FB%" reboot

echo.
echo Done. The first boot takes about 5 minutes: Android starts first, then the screen goes
echo black while Ubuntu is unpacked (only the first time), then Lomiri appears.
pause
exit /b 0

:fail
echo.
echo Something failed. Nothing more was written; see README.txt (Troubleshooting).
pause
exit /b 1
