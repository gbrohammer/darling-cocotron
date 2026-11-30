// CGEventSourceSecondsSinceLastEventType() for any input event of the combined session and HID
// states: on macOS the time since the last input anywhere in the login session. Darling takes it
// from the desktop (ext-idle-notify-v1 on Wayland, then org.gnome.Mutter.IdleMonitor, then
// org.freedesktop.ScreenSaver; see CGSessionIdle.m) and from the input of the process itself,
// whichever is newer. Without any of those sources the answer is what it was before: the time
// since the process's own last input, 0 when it has had none.
//
// The session-wide value depends on the user, so this checks what holds either way:
// - the process's own input counts (the answer is at most the time since it);
// - the answers are never negative, and the per-type and private-state answers are unchanged;
// - "fallback" (run in a child, as the source is chosen once per process): with no Wayland
//   display and an unreachable session bus, the previous behaviour exactly.
// Prints PASS or FAIL lines and exits non-zero on failure. On macOS the fallback child is skipped.
//
// Copyright (C) 2026 Lubos Dolezel
#include <ApplicationServices/ApplicationServices.h>
#include <spawn.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/wait.h>
#include <unistd.h>

extern char** environ;

static int g_failed;

#define CHECK(cond, ...) do { if (!(cond)) { g_failed++; printf("FAIL line %d: ", __LINE__); printf(__VA_ARGS__); printf("\n"); } } while (0)

static double anyInput(CGEventSourceStateID state)
{
    return CGEventSourceSecondsSinceLastEventType(state, kCGAnyInputEventType);
}

static void postHIDMouseMove(void)
{
    CGEventSourceRef hid = CGEventSourceCreate(kCGEventSourceStateHIDSystemState);
    CGEventRef e = CGEventCreateMouseEvent(hid, kCGEventMouseMoved, CGPointMake(10, 10), kCGMouseButtonLeft);
    CGEventPost(kCGHIDEventTap, e);
    CFRelease(e);
    CFRelease(hid);
}

static int fallback(void)
{
    // Before the first call, which chooses the source.
    unsetenv("WAYLAND_DISPLAY");
    setenv("DBUS_SESSION_BUS_ADDRESS", "unix:path=/nonexistent/darling-idle-test/bus", 1);

    CHECK(anyInput(kCGEventSourceStateCombinedSessionState) == 0, "no source and no input: 0 (got %f)",
        anyInput(kCGEventSourceStateCombinedSessionState));
    CHECK(anyInput(kCGEventSourceStateHIDSystemState) == 0, "no source and no input, HID state: 0");

    postHIDMouseMove();
    usleep(1200 * 1000);
    double combined = anyInput(kCGEventSourceStateCombinedSessionState);
    CHECK(combined >= 1.1 && combined < 3, "no source: the time since the process's own input (got %f)", combined);
    CHECK(CGEventSourceSecondsSinceLastEventType(kCGEventSourceStateCombinedSessionState, kCGEventKeyDown) == 0,
        "a type that never happened, combined state: 0 as before");
    return g_failed;
}

int main(int argc, char** argv)
{
    setvbuf(stdout, NULL, _IOLBF, 0);
    if (argc > 1 && strcmp(argv[1], "fallback") == 0)
    {
        int failed = fallback();
        printf("%s fallback\n", failed ? "FAIL" : "PASS");
        return failed ? 1 : 0;
    }

    double before = anyInput(kCGEventSourceStateCombinedSessionState);
    CHECK(before >= 0, "never negative (got %f)", before);

    postHIDMouseMove();
    double combined = anyInput(kCGEventSourceStateCombinedSessionState);
    double hid = anyInput(kCGEventSourceStateHIDSystemState);
    CHECK(combined < 0.5, "the process's own input counts, combined state (got %f)", combined);
    CHECK(hid < 0.5, "the process's own input counts, HID state (got %f)", hid);

    usleep(1200 * 1000);
    combined = anyInput(kCGEventSourceStateCombinedSessionState);
    CHECK(combined >= 0 && combined < 1.5, "at most the time since the process's own input (got %f)", combined);

    // Per-type answers come from the process's own events, as before.
    double moved = CGEventSourceSecondsSinceLastEventType(kCGEventSourceStateCombinedSessionState, kCGEventMouseMoved);
    CHECK(moved >= 1.1 && moved < 3, "per-type answer is the process's own (got %f)", moved);

    // A private state is the source's own: no session input in it.
    CGEventSourceRef priv = CGEventSourceCreate(kCGEventSourceStatePrivate);
    double privateAny = anyInput(CGEventSourceGetSourceStateID(priv));
    CHECK(privateAny > 1.0, "a private state with no events: the time since startup (got %f)", privateAny);
    CFRelease(priv);

    // Darling's view of the host; the fallback is Darling's own behaviour.
    if (access("/Volumes/SystemRoot", F_OK) == 0)
    {
        pid_t child;
        char* childArgv[] = { argv[0], "fallback", NULL };
        int status = 0;
        if (posix_spawn(&child, argv[0], NULL, NULL, childArgv, environ) != 0 || waitpid(child, &status, 0) != child)
            CHECK(0, "cannot run the fallback child");
        else
            CHECK(WIFEXITED(status) && WEXITSTATUS(status) == 0, "fallback child failed (status %d)", status);
    }

    printf("%s session idle time\n", g_failed ? "FAIL" : "PASS");
    return g_failed ? 1 : 0;
}
