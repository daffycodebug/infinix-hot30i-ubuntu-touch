/*
 * x669c-xwlfix: LD_PRELOAD shim for Xwayland 1.20 under Lomiri (Mir 1.8).
 *
 * Xwayland keeps one shm wl_buffer per window and re-attaches it after every redraw,
 * usually before the compositor has released it. Mir 1.8 treats such a commit as
 * "nothing new": it never sends the frame callback, and Xwayland, which waits for
 * that callback before committing again, stops updating the window after the first
 * frame or two.
 *
 * The shim tracks each shm buffer's pool fd/offset/geometry. When a buffer that was
 * already attached once is attached again, it attaches a fresh wl_buffer created on
 * the same memory instead (no pixel copy), so Mir sees a new buffer every frame. The
 * previous alias is destroyed after the next commit of that surface.
 *
 * All wl_proxy_marshal* calls are intercepted and forwarded through the
 * wl_proxy_marshal_array* entry points, so the variadic arguments are decoded with
 * the method signature.
 */
#define _GNU_SOURCE
#include <stdarg.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <fcntl.h>
#include <unistd.h>
#include <wayland-client-core.h>
#include <wayland-client-protocol.h>

#define MAX_TRACK 2048
#define WL_CLOSURE_MAX_ARGS 20     /* libwayland-private.h */

struct pool {
    struct wl_proxy *proxy;
    struct wl_proxy *shm;
    int fd;
    int32_t size;
};

struct buffer {
    struct wl_proxy *proxy;
    struct wl_proxy *shm;
    int fd;
    int32_t pool_size, offset, width, height, stride;
    uint32_t format;
    int attached;
};

struct stale {
    struct wl_proxy *surface;
    struct wl_proxy *alias;
};

static struct pool pools[MAX_TRACK];
static struct buffer buffers[MAX_TRACK];
static struct stale stales[MAX_TRACK];
static int debug = -1;
static unsigned long aliases_made;

static const struct wl_interface *iface_of(struct wl_proxy *p)
{
    /* struct wl_proxy starts with struct wl_object, whose first member is the interface */
    return p ? *(const struct wl_interface **)p : NULL;
}

static int is(struct wl_proxy *p, const char *name)
{
    const struct wl_interface *i = iface_of(p);
    return i && strcmp(i->name, name) == 0;
}

static int decode(const char *sig, va_list ap, union wl_argument *args)
{
    int n = 0;
    for (; *sig && n < WL_CLOSURE_MAX_ARGS; sig++) {
        switch (*sig) {
        case 'i': args[n++].i = va_arg(ap, int32_t); break;
        case 'u': args[n++].u = va_arg(ap, uint32_t); break;
        case 'f': args[n++].f = va_arg(ap, wl_fixed_t); break;
        case 's': args[n++].s = va_arg(ap, const char *); break;
        case 'o': args[n++].o = va_arg(ap, struct wl_object *); break;
        case 'n': args[n++].o = va_arg(ap, struct wl_object *); break;
        case 'a': args[n++].a = va_arg(ap, struct wl_array *); break;
        case 'h': args[n++].h = va_arg(ap, int32_t); break;
        default: break;            /* version digits and '?' */
        }
    }
    return n;
}

static struct pool *find_pool(struct wl_proxy *p)
{
    for (int i = 0; i < MAX_TRACK; i++)
        if (pools[i].proxy == p) return &pools[i];
    return NULL;
}

static struct buffer *find_buffer(struct wl_proxy *p)
{
    for (int i = 0; i < MAX_TRACK; i++)
        if (buffers[i].proxy == p) return &buffers[i];
    return NULL;
}

static void destroy_buffer_proxy(struct wl_proxy *b)
{
    wl_proxy_marshal_array(b, WL_BUFFER_DESTROY, NULL);
    wl_proxy_destroy(b);
}

/* A new wl_buffer on the same shm memory as `b`. */
static struct wl_proxy *make_alias(struct buffer *b)
{
    union wl_argument a[6];
    a[0].o = NULL; a[1].h = b->fd; a[2].i = b->pool_size;
    struct wl_proxy *pool = wl_proxy_marshal_array_constructor(b->shm, WL_SHM_CREATE_POOL, a,
                                                               &wl_shm_pool_interface);
    if (!pool) return NULL;
    a[0].o = NULL; a[1].i = b->offset; a[2].i = b->width; a[3].i = b->height;
    a[4].i = b->stride; a[5].u = b->format;
    struct wl_proxy *alias = wl_proxy_marshal_array_constructor(pool, WL_SHM_POOL_CREATE_BUFFER, a,
                                                                &wl_buffer_interface);
    wl_proxy_marshal_array(pool, WL_SHM_POOL_DESTROY, NULL);
    wl_proxy_destroy(pool);
    aliases_made++;
    if (debug && aliases_made % 100 == 1)
        fprintf(stderr, "x669c-xwlfix: %lu aliases so far\n", aliases_made);
    return alias;
}

static void queue_stale(struct wl_proxy *surface, struct wl_proxy *alias)
{
    for (int i = 0; i < MAX_TRACK; i++)
        if (!stales[i].alias) { stales[i].surface = surface; stales[i].alias = alias; return; }
    destroy_buffer_proxy(alias);    /* table full: drop it now */
}

/* After a surface commit, the aliases it showed before are no longer needed. */
static void flush_stale(struct wl_proxy *surface, struct wl_proxy *keep)
{
    for (int i = 0; i < MAX_TRACK; i++)
        if (stales[i].alias && stales[i].surface == surface && stales[i].alias != keep) {
            destroy_buffer_proxy(stales[i].alias);
            stales[i].alias = NULL;
        }
}

static struct wl_proxy *current_alias[MAX_TRACK];   /* per surface slot: alias attached last */
static struct wl_proxy *alias_surface[MAX_TRACK];

static struct wl_proxy **alias_slot(struct wl_proxy *surface)
{
    int free_slot = -1;
    for (int i = 0; i < MAX_TRACK; i++) {
        if (alias_surface[i] == surface) return &current_alias[i];
        if (!alias_surface[i] && free_slot < 0) free_slot = i;
    }
    if (free_slot < 0) return NULL;
    alias_surface[free_slot] = surface;
    current_alias[free_slot] = NULL;
    return &current_alias[free_slot];
}

static void forget_surface(struct wl_proxy *surface)
{
    for (int i = 0; i < MAX_TRACK; i++)
        if (alias_surface[i] == surface) { alias_surface[i] = NULL; current_alias[i] = NULL; }
    flush_stale(surface, NULL);
}

void wl_proxy_marshal(struct wl_proxy *proxy, uint32_t opcode, ...)
{
    union wl_argument args[WL_CLOSURE_MAX_ARGS];
    const struct wl_interface *iface = iface_of(proxy);
    va_list ap;

    if (debug < 0) debug = getenv("X669C_XWLFIX_DEBUG") != NULL;
    va_start(ap, opcode);
    decode(iface->methods[opcode].signature, ap, args);
    va_end(ap);

    if (is(proxy, "wl_surface") && opcode == WL_SURFACE_ATTACH) {
        struct buffer *b = args[0].o ? find_buffer((struct wl_proxy *)args[0].o) : NULL;
        struct wl_proxy **slot = alias_slot(proxy);
        if (slot && *slot) {                /* the previous alias goes once this one is shown */
            queue_stale(proxy, *slot);
            *slot = NULL;
        }
        if (b && b->attached && slot) {
            struct wl_proxy *alias = make_alias(b);
            if (alias) { args[0].o = (struct wl_object *)alias; *slot = alias; }
        } else if (b) {
            b->attached = 1;
        }
        wl_proxy_marshal_array(proxy, opcode, args);
        return;
    }

    wl_proxy_marshal_array(proxy, opcode, args);

    if (is(proxy, "wl_surface") && opcode == WL_SURFACE_COMMIT) {
        struct wl_proxy **slot = alias_slot(proxy);
        flush_stale(proxy, slot ? *slot : NULL);
    } else if (is(proxy, "wl_surface") && opcode == WL_SURFACE_DESTROY) {
        forget_surface(proxy);
    } else if (is(proxy, "wl_buffer") && opcode == WL_BUFFER_DESTROY) {
        struct buffer *b = find_buffer(proxy);
        if (b) { close(b->fd); memset(b, 0, sizeof *b); }
    } else if (is(proxy, "wl_shm_pool") && opcode == WL_SHM_POOL_DESTROY) {
        struct pool *p = find_pool(proxy);
        if (p) { close(p->fd); memset(p, 0, sizeof *p); }
    } else if (is(proxy, "wl_shm_pool") && opcode == WL_SHM_POOL_RESIZE) {
        struct pool *p = find_pool(proxy);
        if (p) p->size = args[0].i;
    }
}

static struct wl_proxy *after_constructor(struct wl_proxy *proxy, uint32_t opcode,
                                          union wl_argument *args, struct wl_proxy *made)
{
    if (!made) return made;
    if (is(proxy, "wl_shm") && opcode == WL_SHM_CREATE_POOL) {
        struct pool *p = find_pool(NULL);
        if (p) {
            p->proxy = made; p->shm = proxy;
            p->fd = fcntl(args[1].h, F_DUPFD_CLOEXEC, 0);
            p->size = args[2].i;
            if (p->fd < 0) memset(p, 0, sizeof *p);
        }
    } else if (is(proxy, "wl_shm_pool") && opcode == WL_SHM_POOL_CREATE_BUFFER) {
        struct pool *p = find_pool(proxy);
        struct buffer *b = p ? find_buffer(NULL) : NULL;
        if (b) {
            b->fd = fcntl(p->fd, F_DUPFD_CLOEXEC, 0);
            if (b->fd >= 0) {
                b->proxy = made; b->shm = p->shm; b->pool_size = p->size;
                b->offset = args[1].i; b->width = args[2].i; b->height = args[3].i;
                b->stride = args[4].i; b->format = args[5].u; b->attached = 0;
            }
        }
    }
    return made;
}

struct wl_proxy *wl_proxy_marshal_constructor(struct wl_proxy *proxy, uint32_t opcode,
                                              const struct wl_interface *interface, ...)
{
    union wl_argument args[WL_CLOSURE_MAX_ARGS];
    va_list ap;
    va_start(ap, interface);
    decode(iface_of(proxy)->methods[opcode].signature, ap, args);
    va_end(ap);
    return after_constructor(proxy, opcode, args,
                             wl_proxy_marshal_array_constructor(proxy, opcode, args, interface));
}

struct wl_proxy *wl_proxy_marshal_constructor_versioned(struct wl_proxy *proxy, uint32_t opcode,
                                                        const struct wl_interface *interface,
                                                        uint32_t version, ...)
{
    union wl_argument args[WL_CLOSURE_MAX_ARGS];
    va_list ap;
    va_start(ap, version);
    decode(iface_of(proxy)->methods[opcode].signature, ap, args);
    va_end(ap);
    return after_constructor(proxy, opcode, args,
                             wl_proxy_marshal_array_constructor_versioned(proxy, opcode, args,
                                                                          interface, version));
}
