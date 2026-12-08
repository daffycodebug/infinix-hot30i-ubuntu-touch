# Run a command in a private mount namespace (util-linux unshare from the Ubuntu rootfs).
M=/halium/merged
exec $M/lib/ld-linux-aarch64.so.1 --library-path $M/lib/aarch64-linux-gnu:$M/usr/lib/aarch64-linux-gnu $M/usr/bin/unshare --mount --propagation private /system/bin/sh "$@"
