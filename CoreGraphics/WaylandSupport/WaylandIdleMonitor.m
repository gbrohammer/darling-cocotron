/* The idle time of the Wayland session, from ext-idle-notify-v1.

 Permission is hereby granted, free of charge, to any person obtaining a copy of
 this software and associated documentation files (the "Software"), to deal in
 the Software without restriction, including without limitation the rights to
 use, copy, modify, merge, publish, distribute, sublicense, and/or sell copies
 of the Software, and to permit persons to whom the Software is furnished to do
 so, subject to the following conditions:

 The above copyright notice and this permission notice shall be included in all
 copies or substantial portions of the Software.

 THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR
 IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY,
 FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE
 AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER
 LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM,
 OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN THE
 SOFTWARE. */

#include "WaylandIdleMonitor.h"
#include "WaylandLibrary.h"
#include "WaylandProtocol.h"
#include <elfcalls.h>
#include <errno.h>
#include <poll.h>
#include <pthread.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/time.h>
#include <time.h>

extern struct elf_calls *_elfcalls;

// The timeout of the notification: the granularity of the answer, and how long input must pause
// before the compositor tells. Short, so the idle time is close to the truth, but long enough that
// typing does not turn into a stream of idled/resumed pairs.
#define kIdleTimeoutMs 1000u

// Only the libwayland-client functions (the list WaylandLibrary.h keeps), resolved into a table of
// this file's own: WaylandLibraryLoad() also requires libxkbcommon, which this does not need, and
// WaylandLibrary.m checks the opcodes of every protocol the backends use, whose tables CoreGraphics
// does not carry.
static struct {
#define IDLE_FUNCTION_POINTER(name) __typeof__(name) *name;
    WAYLAND_CLIENT_FUNCTIONS(IDLE_FUNCTION_POINTER)
#undef IDLE_FUNCTION_POINTER
} W;

enum { kKindRegistry = 1, kKindNotification = 2 };

static pthread_mutex_t gLock = PTHREAD_MUTEX_INITIALIZER;
static pthread_cond_t gCond = PTHREAD_COND_INITIALIZER;
// 0 while the thread sets up, 1 when watching, -1 when it failed (gWhy says why).
static int gSetup;
static bool gStarted;
static char gWhy[160];

static struct wl_display *gDisplay;
static struct wl_proxy *gRegistry, *gSeat, *gNotifier, *gNotification;
static uint32_t gNotifierVersion;

// Read without the lock by WaylandIdleMonitorSeconds.
static bool gIdle;
static uint64_t gIdledAt; // CLOCK_UPTIME_RAW nanoseconds of the last idled event
static bool gAlive;

static uint64_t nowNs(void) {
    return clock_gettime_nsec_np(CLOCK_UPTIME_RAW);
}

static void setupDone(int result, const char *why) {
    pthread_mutex_lock(&gLock);
    // After WaylandIdleMonitorStart gave up waiting, the answer it gave stands.
    if (gSetup != 0) {
        pthread_mutex_unlock(&gLock);
        return;
    }
    if (why != NULL)
        snprintf(gWhy, sizeof(gWhy), "%s", why);
    gSetup = result;
    __atomic_store_n(&gAlive, result > 0, __ATOMIC_RELEASE);
    pthread_cond_broadcast(&gCond);
    pthread_mutex_unlock(&gLock);
}

static bool opcodeIs(const struct wl_interface *interface, bool event, int opcode, const char *name) {
    int count = event ? interface->event_count : interface->method_count;
    const struct wl_message *messages = event ? interface->events : interface->methods;
    return opcode < count && strcmp(messages[opcode].name, name) == 0;
}

static bool checkOpcodes(void) {
    return opcodeIs(&wl_display_interface, false, WP_DISPLAY_GET_REGISTRY, "get_registry") &&
           opcodeIs(&wl_registry_interface, false, WP_REGISTRY_BIND, "bind") &&
           opcodeIs(&wl_registry_interface, true, WP_REGISTRY_EV_GLOBAL, "global") &&
           opcodeIs(&ext_idle_notifier_v1_interface, false, EXT_IDLE_NOTIFIER_GET_IDLE_NOTIFICATION,
                    "get_idle_notification") &&
           opcodeIs(&ext_idle_notifier_v1_interface, false, EXT_IDLE_NOTIFIER_GET_INPUT_IDLE_NOTIFICATION,
                    "get_input_idle_notification") &&
           opcodeIs(&ext_idle_notification_v1_interface, true, EXT_IDLE_NOTIFICATION_EV_IDLED, "idled") &&
           opcodeIs(&ext_idle_notification_v1_interface, true, EXT_IDLE_NOTIFICATION_EV_RESUMED, "resumed");
}

static struct wl_proxy *bindGlobal(uint32_t name, const struct wl_interface *interface, uint32_t version) {
    union wl_argument args[4] = {{.u = name}, {.s = interface->name}, {.u = version}, {.o = NULL}};
    return W.wl_proxy_marshal_array_flags(gRegistry, WP_REGISTRY_BIND, interface, version, 0, args);
}

// Called by libwayland on the monitor thread (wl_proxy_add_dispatcher, see WaylandLibrary.h).
static int dispatch(const void *data, void *target, uint32_t opcode, const struct wl_message *message,
                    union wl_argument *args) {
    (void) target;
    (void) message;
    switch ((int) (uintptr_t) data) {
    case kKindRegistry:
        if (opcode != WP_REGISTRY_EV_GLOBAL || args[1].s == NULL)
            break;
        // The first seat: what multi-seat would need is not something macOS has either.
        if (gSeat == NULL && strcmp(args[1].s, "wl_seat") == 0)
            gSeat = bindGlobal(args[0].u, &wl_seat_interface, 1);
        else if (gNotifier == NULL && strcmp(args[1].s, "ext_idle_notifier_v1") == 0) {
            gNotifierVersion = args[2].u < 2 ? args[2].u : 2;
            gNotifier = bindGlobal(args[0].u, &ext_idle_notifier_v1_interface, gNotifierVersion);
        }
        break;
    case kKindNotification:
        if (opcode == EXT_IDLE_NOTIFICATION_EV_IDLED) {
            __atomic_store_n(&gIdledAt, nowNs(), __ATOMIC_RELAXED);
            __atomic_store_n(&gIdle, true, __ATOMIC_RELEASE);
        } else if (opcode == EXT_IDLE_NOTIFICATION_EV_RESUMED) {
            __atomic_store_n(&gIdle, false, __ATOMIC_RELEASE);
        }
        break;
    }
    return 0;
}

static bool loadLibrary(const char **why) {
    if (_elfcalls == NULL) {
        *why = "native library loading isn't available";
        return false;
    }
    void *handle = _elfcalls->dlopen("libwayland-client.so.0");
    if (handle == NULL) {
        *why = "cannot load libwayland-client.so.0";
        return false;
    }
#define IDLE_RESOLVE(name)                                                     \
    if ((W.name = _elfcalls->dlsym(handle, #name)) == NULL) {                  \
        *why = "libwayland-client lacks " #name;                               \
        return false;                                                          \
    }
    WAYLAND_CLIENT_FUNCTIONS(IDLE_RESOLVE)
#undef IDLE_RESOLVE
    return true;
}

static bool setUp(const char **why) {
    if (!checkOpcodes()) {
        *why = "the opcodes in WaylandProtocol.h do not match the generated tables";
        return false;
    }
    if (!loadLibrary(why))
        return false;

    gDisplay = W.wl_display_connect(NULL);
    if (gDisplay == NULL) {
        *why = "cannot connect to the compositor";
        return false;
    }

    union wl_argument registryArgs[1] = {{.o = NULL}};
    gRegistry = W.wl_proxy_marshal_array_flags((struct wl_proxy *) gDisplay, WP_DISPLAY_GET_REGISTRY,
                                               &wl_registry_interface, 1, 0, registryArgs);
    if (gRegistry == NULL) {
        *why = "cannot get the registry";
        return false;
    }
    W.wl_proxy_add_dispatcher(gRegistry, dispatch, (void *) (uintptr_t) kKindRegistry, NULL);
    // The globals, then the events of the objects bound meanwhile.
    if (W.wl_display_roundtrip(gDisplay) < 0 || W.wl_display_roundtrip(gDisplay) < 0) {
        *why = "the compositor connection failed during setup";
        return false;
    }
    if (gNotifier == NULL) {
        *why = "the compositor does not offer ext_idle_notifier_v1";
        return false;
    }
    if (gSeat == NULL) {
        *why = "the compositor offers no wl_seat";
        return false;
    }

    // Version 2's input notification counts input alone and ignores idle inhibitors: the time since
    // the last input, which is the question. Version 1's notification stays "active" while anything
    // inhibits idling (a playing video), which is the best a version 1 compositor can say.
    uint32_t opcode = gNotifierVersion >= 2 ? EXT_IDLE_NOTIFIER_GET_INPUT_IDLE_NOTIFICATION
                                            : EXT_IDLE_NOTIFIER_GET_IDLE_NOTIFICATION;
    union wl_argument args[3] = {{.o = NULL}, {.u = kIdleTimeoutMs}, {.o = (struct wl_object *) gSeat}};
    gNotification = W.wl_proxy_marshal_array_flags(gNotifier, opcode, &ext_idle_notification_v1_interface,
                                                   gNotifierVersion, 0, args);
    if (gNotification == NULL) {
        *why = "cannot create the idle notification";
        return false;
    }
    W.wl_proxy_add_dispatcher(gNotification, dispatch, (void *) (uintptr_t) kKindNotification, NULL);
    if (W.wl_display_roundtrip(gDisplay) < 0) {
        *why = "the compositor refused the idle notification";
        return false;
    }
    return true;
}

static void *monitorThread(void *unused) {
    (void) unused;
    pthread_setname_np("org.darlinghq.CoreGraphics.idle-monitor");

    const char *why = NULL;
    if (!setUp(&why)) {
        if (gDisplay != NULL) {
            W.wl_display_disconnect(gDisplay);
            gDisplay = NULL;
        }
        setupDone(-1, why);
        return NULL;
    }
    setupDone(1, gNotifierVersion >= 2 ? "ext_idle_notifier_v1 v2 (input idle notification)"
                                       : "ext_idle_notifier_v1 v1 (idle notification, honours inhibitors)");

    // Blocks in poll() between events, so the time an idled event is recorded is the time it was sent.
    int fd = W.wl_display_get_fd(gDisplay);
    for (;;) {
        while (W.wl_display_prepare_read(gDisplay) != 0) {
            if (W.wl_display_dispatch_pending(gDisplay) < 0)
                goto lost;
        }
        if (W.wl_display_flush(gDisplay) < 0 && errno != EAGAIN) {
            W.wl_display_cancel_read(gDisplay);
            goto lost;
        }
        struct pollfd pfd = {.fd = fd, .events = POLLIN};
        int ready = poll(&pfd, 1, -1);
        if (ready > 0) {
            if (W.wl_display_read_events(gDisplay) < 0)
                goto lost;
        } else {
            W.wl_display_cancel_read(gDisplay);
            if (ready < 0 && errno != EINTR)
                goto lost;
        }
        if (W.wl_display_dispatch_pending(gDisplay) < 0)
            goto lost;
    }

lost:
    // Nothing else uses this connection, so it is left open (another thread may be reading the
    // state); the callers move on to the next source.
    __atomic_store_n(&gAlive, false, __ATOMIC_RELEASE);
    return NULL;
}

bool WaylandIdleMonitorStart(char *why, size_t size) {
    pthread_mutex_lock(&gLock);
    if (!gStarted) {
        gStarted = true;
        const char *display = getenv("WAYLAND_DISPLAY");
        pthread_t thread;
        pthread_attr_t attr;
        if (display == NULL || display[0] == '\0') {
            snprintf(gWhy, sizeof(gWhy), "WAYLAND_DISPLAY is not set");
            gSetup = -1;
        } else {
            pthread_attr_init(&attr);
            pthread_attr_setdetachstate(&attr, PTHREAD_CREATE_DETACHED);
            if (pthread_create(&thread, &attr, monitorThread, NULL) != 0) {
                snprintf(gWhy, sizeof(gWhy), "cannot start the monitor thread");
                gSetup = -1;
            }
            pthread_attr_destroy(&attr);
        }
    }

    // A compositor that does not answer within a second is taken as absent, for good: the thread
    // may still finish, but the source has been chosen by then.
    struct timeval tv;
    gettimeofday(&tv, NULL);
    struct timespec deadline = {.tv_sec = tv.tv_sec + 1, .tv_nsec = (long) tv.tv_usec * 1000};
    while (gSetup == 0) {
        if (pthread_cond_timedwait(&gCond, &gLock, &deadline) == ETIMEDOUT && gSetup == 0) {
            snprintf(gWhy, sizeof(gWhy), "the compositor did not answer within a second");
            gSetup = -1;
            __atomic_store_n(&gAlive, false, __ATOMIC_RELEASE);
        }
    }
    bool ok = gSetup > 0;
    if (why != NULL && size > 0)
        snprintf(why, size, "%s", gWhy);
    pthread_mutex_unlock(&gLock);
    return ok;
}

bool WaylandIdleMonitorSeconds(double *seconds) {
    if (!__atomic_load_n(&gAlive, __ATOMIC_ACQUIRE))
        return false;
    if (!__atomic_load_n(&gIdle, __ATOMIC_ACQUIRE)) {
        // Input within the last timeout (or since the notification was made).
        *seconds = 0;
        return true;
    }
    uint64_t idledAt = __atomic_load_n(&gIdledAt, __ATOMIC_RELAXED), now = nowNs();
    *seconds = (now > idledAt ? (now - idledAt) / 1e9 : 0) + kIdleTimeoutMs / 1000.0;
    return true;
}
