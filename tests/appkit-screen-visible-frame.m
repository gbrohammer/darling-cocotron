/*
 Copyright (C) 2026 Darling Developers

 Licensed under the MIT license, the same as the rest of this project.
*/
// A screen's visible frame is its frame without the room the desktop reserves for panels and docks, as on
// macOS it leaves out the menu bar and the Dock. On X11 that room is what the window manager keeps out of the
// work area (_NET_WORKAREA). The program prints every screen's frame and visible frame and checks that the
// visible frame lies inside the frame. Given the main screen's expected visible frame in points as
// "x y width height" (from the work area: xprop -root _NET_WORKAREA, divided by the scale), it checks that too.
// Prints PASS/FAIL lines.
#import <AppKit/AppKit.h>
#include <math.h>
#include <stdio.h>
#include <stdlib.h>

static int failures;
#define CHECK(cond, ...) do { if (cond) printf("PASS "); else { printf("FAIL "); failures++; } printf(__VA_ARGS__); printf("\n"); } while (0)

static BOOL near(CGFloat a, CGFloat b) {
    return fabs(a - b) <= 1;
}

int main(int argc, char **argv) {
    setvbuf(stdout, NULL, _IONBF, 0);
    @autoreleasepool {
        [NSApplication sharedApplication];
        NSArray *screens = [NSScreen screens];
        CHECK([screens count] > 0, "there is a screen");
        for (NSScreen *screen in screens) {
            NSRect frame = [screen frame], visible = [screen visibleFrame];
            printf("screen %s frame %s visible %s\n", [[screen localizedName] UTF8String] ?: "?",
                   NSStringFromRect(frame).UTF8String, NSStringFromRect(visible).UTF8String);
            CHECK(NSContainsRect(frame, visible) && NSWidth(visible) > 0 && NSHeight(visible) > 0,
                  "the visible frame lies inside the frame");
        }
        if (argc == 5) {
            NSRect expected = NSMakeRect(atof(argv[1]), atof(argv[2]), atof(argv[3]), atof(argv[4]));
            NSRect visible = [[screens firstObject] visibleFrame];
            CHECK(near(NSMinX(visible), NSMinX(expected)) && near(NSMinY(visible), NSMinY(expected)) &&
                  near(NSWidth(visible), NSWidth(expected)) && near(NSHeight(visible), NSHeight(expected)),
                  "the main screen's visible frame is the work area (%s, expected %s)",
                  NSStringFromRect(visible).UTF8String, NSStringFromRect(expected).UTF8String);
        }
    }
    return failures != 0;
}
