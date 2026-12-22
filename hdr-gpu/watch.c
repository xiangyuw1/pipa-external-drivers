#include <android/binder_ibinder.h>
#include <android/binder_parcel.h>
#include <android/binder_status.h>
#include <dlfcn.h>
#include <errno.h>
#include <poll.h>
#include <signal.h>
#include <stdatomic.h>
#include <sys/eventfd.h>
#include <sys/system_properties.h>
#include <time.h>
#include <unistd.h>

#include "output.h"

#define OWNER "/data/adb/pipa-hdr-gpu/owner"
#define STOP "/data/adb/pipa-hdr-gpu/stop"
#define TIMEOUT "/system/bin/timeout 3 /system/bin/"

enum { DISPLAY_TOKEN = 7, ADD_LISTENER = 55, REMOVE_LISTENER = 56 };
static int events;
static atomic_int layers = -1;
static atomic_llong dimensions;
static volatile sig_atomic_t stopping;
static bool owned, blocked;
static char pid[PROP_VALUE_MAX];

static void shutdown_requested(int signal_number) {
    stopping = signal_number;
}

static void *create(void *context) {
    return context;
}

static void destroy(void *context) {
    (void)context;
}

static binder_status_t receive(AIBinder *binder, transaction_code_t code,
                               const AParcel *in, AParcel *out) {
    (void)binder;
    (void)out;
    if (code == 2) return STATUS_OK;
    if (code != 1) return STATUS_UNKNOWN_TRANSACTION;
    int32_t count, width, height;
    if (AParcel_readInt32(in, &count) || AParcel_readInt32(in, &width) ||
        AParcel_readInt32(in, &height) || count < 0 || width < 0 || height < 0)
        return STATUS_BAD_VALUE;
    int64_t size = ((int64_t)width << 32) | height;
    int previous = atomic_exchange(&layers, count);
    if (atomic_exchange(&dimensions, size) != size || count != previous)
        eventfd_write(events, 1);
    return STATUS_OK;
}

static bool request(AIBinder *composer, int code, AIBinder **display, AIBinder *listener) {
    AParcel *in = NULL, *out = NULL;
    AStatus *status = NULL;
    bool ok = false;
    if (AIBinder_prepareTransaction(composer, &in)) goto done;
    if (code == DISPLAY_TOKEN) {
        if (AParcel_writeInt64(in, 0)) goto done;
    } else if (AParcel_writeStrongBinder(in, *display) || AParcel_writeStrongBinder(in, listener)) {
        goto done;
    }
    if (AIBinder_transact(composer, code, &in, &out, 0) ||
        AParcel_readStatusHeader(out, &status) || !AStatus_isOk(status)) goto done;
    ok = code != DISPLAY_TOKEN || (!AParcel_readStrongBinder(out, display) && *display);
done:
    if (status) AStatus_delete(status);
    if (out) AParcel_delete(out);
    if (in) AParcel_delete(in);
    return ok;
}

static bool same_service(void) {
    char current[PROP_VALUE_MAX];
    return __system_property_get("init.svc_debug_pid.surfaceflinger", current) && !strcmp(pid, current);
}

static bool snapshot(struct output *state) {
    FILE *stream = popen(TIMEOUT "dumpsys SurfaceFlinger", "r");
    if (!stream) return false;
    *state = parse_output(stream);
    bool valid = !ferror(stream) && feof(stream);
    return pclose(stream) == 0 && valid && same_service();
}

static bool restore(void) {
    if (!owned) return true;
    struct output state;
    if (!snapshot(&state)) return false;
    if (state.unmanaged) {
        if (system(TIMEOUT "service call SurfaceFlinger 1023 i32 258 >/dev/null")) return false;
        usleep(180000);
        if (!snapshot(&state) || !state.original) return false;
        puts("restored 258");
    } else if (!state.original) {
        puts("display setting changed externally, leaving it alone");
    }
    owned = false;
    return unlink(OWNER) == 0;
}

static bool update(void) {
    if (layers == 0) {
        blocked = false;
        return restore();
    }
    if (blocked) return true;
    struct output state;
    if (!snapshot(&state)) return false;
    if (owned) {
        if (state.unmanaged && state.native && eligible(state)) return true;
        blocked = !state.unmanaged || !state.native;
        return restore();
    }
    if (!state.original || !state.pq || !eligible(state) || layers == 0) return true;
    FILE *marker = fopen(OWNER, "w");
    if (!marker) return false;
    int written = fprintf(marker, "%s\n", pid);
    if (fclose(marker) || written <= 0 || !same_service()) return false;
    owned = true;
    if (system(TIMEOUT "service call SurfaceFlinger 1023 i32 1 >/dev/null")) return false;
    usleep(250000);
    if (!snapshot(&state)) return false;
    if (!state.unmanaged || !state.native || !eligible(state) || layers == 0) {
        blocked = true;
        return restore();
    }
    puts("PQ CLIENT -> NATIVE");
    return true;
}

static bool enabled(void) {
    return !stopping && same_service() && access(STOP, F_OK) && access("disable", F_OK) && access("remove", F_OK);
}

static int watch(AIBinder *composer, AIBinder *display, AIBinder *listener) {
    if (!request(composer, ADD_LISTENER, &display, listener)) return 1;
    puts("listening on display 0");
    struct pollfd source = {.fd = events, .events = POLLIN};
    time_t due = 0;
    while (enabled()) {
        struct timespec now;
        clock_gettime(CLOCK_MONOTONIC, &now);
        int result = poll(&source, 1, now.tv_sec >= due ? 0 : 1000);
        if (result < 0 && errno == EINTR) continue;
        if (result < 0) break;
        if (result > 0) {
            eventfd_t pending;
            if (eventfd_read(events, &pending)) break;
        } else if (now.tv_sec < due) continue;
        usleep(layers == 0 ? 400000 : 250000);
        if (!enabled() || !update()) break;
        due = now.tv_sec + (owned || layers > 0 ? 5 : 60);
    }
    bool ok = restore();
    if (same_service()) request(composer, REMOVE_LISTENER, &display, listener);
    return ok ? 0 : 1;
}

int main(void) {
    setvbuf(stdout, NULL, _IOLBF, 0);
    signal(SIGTERM, shutdown_requested);
    signal(SIGINT, shutdown_requested);
    events = eventfd(0, EFD_CLOEXEC | EFD_NONBLOCK);
    if (events < 0 || !__system_property_get("init.svc_debug_pid.surfaceflinger", pid)) return 1;
    AIBinder *(*check_service)(const char *) = dlsym(RTLD_DEFAULT, "AServiceManager_checkService");
    void (*start_pool)(void) = dlsym(RTLD_DEFAULT, "ABinderProcess_startThreadPool");
    if (!check_service || !start_pool) return 1;
    AIBinder *composer = check_service("SurfaceFlingerAIDL");
    AIBinder_Class *remote = AIBinder_Class_define("android.gui.ISurfaceComposer", create, destroy, receive);
    AIBinder_Class *local = AIBinder_Class_define("android.gui.IHdrLayerInfoListener", create, destroy, receive);
    AIBinder *display = NULL;
    if (!composer || !remote || !local || !AIBinder_associateClass(composer, remote) ||
        !request(composer, DISPLAY_TOKEN, &display, NULL)) return 1;
    AIBinder *listener = AIBinder_new(local, &events);
    if (!listener) return 1;
    start_pool();
    int result = watch(composer, display, listener);
    if (result) puts("listener or restore failed");
    AIBinder_decStrong(listener);
    AIBinder_decStrong(display);
    AIBinder_decStrong(composer);
    return result;
}
