/*
 * x669c-torchd: flashlight bridge for ayatana-indicator-power on the X669C.
 *
 * The indicator's "Flashlight" switch writes "1"/"0" (or "255") to deviceinfo
 * FlashlightSysfsPath. This MTK kernel has no simple torch file, and driving
 * flashlight_strobe directly doesn't light the LED; Android's camera HAL does
 * (FlashHal -> StrobeDrvFlashlight). So the indicator writes into a FIFO, and we
 * switch the torch through droidmedia (Halium's libdroidmedia via libhybris ->
 * CameraService.setTorchMode). The torch belongs to this process, so it stays alive.
 */
#include <dlfcn.h>
#include <errno.h>
#include <fcntl.h>
#include <signal.h>
#include <stdbool.h>
#include <stdio.h>
#include <string.h>
#include <sys/stat.h>
#include <unistd.h>

#define FIFO "/run/x669c/torch"

static bool (*set_torch)(bool);

static bool load(void)
{
    if (set_torch) return true;
    void *h = dlopen("libhybris-common.so.1", RTLD_LAZY);
    if (!h) return false;
    void *(*adlopen)(const char *, int) = dlsym(h, "android_dlopen");
    void *(*adlsym)(void *, const char *) = dlsym(h, "android_dlsym");
    void *dm = adlopen ? adlopen("libdroidmedia.so", RTLD_NOW) : NULL;
    if (!dm) return false;
    void (*init)(void) = adlsym(dm, "_droid_media_init");
    if (init) init();
    set_torch = adlsym(dm, "droid_media_camera_set_torch_mode");
    return set_torch != NULL;
}

static volatile sig_atomic_t quit;
static void on_signal(int sig) { (void)sig; quit = 1; }

int main(void)
{
    bool on = false;
    signal(SIGTERM, on_signal);
    signal(SIGINT, on_signal);
    mkdir("/run/x669c", 0755);
    unlink(FIFO);
    if (mkfifo(FIFO, 0666) < 0) { perror("mkfifo"); return 1; }
    chmod(FIFO, 0666);   /* umask */
    while (!quit) {
        int fd = open(FIFO, O_RDONLY);       /* blocks until the indicator writes */
        if (fd < 0) { if (errno == EINTR) continue; perror("open"); sleep(1); continue; }
        char buf[16] = {0};
        ssize_t n = read(fd, buf, sizeof buf - 1);
        close(fd);
        if (n <= 0) continue;
        bool want = !(buf[0] == '0' || buf[0] == '\n');
        if (want == on) continue;
        if (!load()) { fprintf(stderr, "droidmedia not available\n"); continue; }
        bool ok = set_torch(want);
        fprintf(stderr, "torch %s: %s\n", want ? "on" : "off", ok ? "ok" : "failed");
        if (ok) on = want;
    }
    if (on && set_torch) set_torch(false);
    unlink(FIFO);
    return 0;
}
