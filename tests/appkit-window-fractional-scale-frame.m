/*
 Copyright (C) 2026 Darling Developers

 Licensed under the MIT license, the same as the rest of this project.
*/
// A display whose device scale is between whole numbers (Xft.dpi 163 is 1.698 on X11) gives applications a
// whole-number backing scale, as macOS does for a "looks like" resolution (backing scales are always whole
// numbers there); windows are drawn at it and the compositor scales them to the display. An application that
// keeps its window placement in pixels at the backing scale (Microsoft Teams: read the frame, convert it to
// pixels, set the frame from those pixels) then settles; at a fractional scale the conversions never closed and
// Teams set its frame again without end, never drawing. The program checks that the backing scale is a whole
// number, then repeats Teams' round trip and checks that the frame stays put and no further resize is reported.
// Also: setting a frame that is the window's present geometry in device pixels sends nothing to the window
// manager, whose ConfigureNotify answer made AppKit's layout set the frame again, without end.
// Run it on a display with a fractional device scale to cover that case; it passes at any scale.
// Prints PASS/FAIL lines.
#import <AppKit/AppKit.h>
#include <math.h>
#include <stdio.h>

static int failures, resizes;
#define CHECK(cond, ...) do { if (cond) printf("PASS "); else { printf("FAIL "); failures++; } printf(__VA_ARGS__); printf("\n"); } while (0)

@interface Counter : NSObject <NSWindowDelegate>
@end
@implementation Counter
- (void) windowDidResize: (NSNotification *) n { resizes++; }
@end

static void spin(double seconds) {
    NSDate *until = [NSDate dateWithTimeIntervalSinceNow: seconds];
    while ([until timeIntervalSinceNow] > 0) {
        NSEvent *e = [NSApp nextEventMatchingMask: NSEventMaskAny untilDate: [NSDate dateWithTimeIntervalSinceNow: 0.05]
                                           inMode: NSDefaultRunLoopMode dequeue: YES];
        if (e)
            [NSApp sendEvent: e];
    }
}

// Teams' round trip: the frame in pixels at the backing scale, rounded, and back.
static void roundTrip(NSWindow *w) {
    CGFloat scale = [w backingScaleFactor];
    NSRect f = [w frame];
    NSRect physical = NSMakeRect(round(f.origin.x * scale), round(f.origin.y * scale), round(f.size.width * scale),
                                 round(f.size.height * scale));
    [w setFrame: NSMakeRect(physical.origin.x / scale, physical.origin.y / scale, physical.size.width / scale,
                            physical.size.height / scale)
        display: YES];
}

int main(void) {
    setvbuf(stdout, NULL, _IONBF, 0);
    @autoreleasepool {
        [NSApplication sharedApplication];
        NSWindow *w = [[NSWindow alloc] initWithContentRect: NSMakeRect(100, 100, 600, 400)
                                                  styleMask: NSWindowStyleMaskTitled | NSWindowStyleMaskResizable
                                                    backing: NSBackingStoreBuffered
                                                      defer: NO];
        Counter *counter = [Counter new];
        [w setDelegate: counter];
        [w makeKeyAndOrderFront: nil];
        spin(1);
        CGFloat scale = [w backingScaleFactor];
        printf("backing scale %g, screen %g\n", scale, [[w screen] backingScaleFactor]);
        CHECK(scale == round(scale) && scale >= 1, "the window's backing scale is a whole number (%g)", scale);
        CHECK([[w screen] backingScaleFactor] == round([[w screen] backingScaleFactor]),
              "the screen's backing scale is a whole number");

        // A frame off the pixel grid (as Teams restores it), then Teams' round trip several times
        [w setFrame: NSMakeRect(120.3, 80.7, 1332.22, 706.16) display: YES];
        spin(0.5);
        roundTrip(w);
        spin(0.5);
        NSRect settled = [w frame];
        resizes = 0;
        for (int i = 0; i < 10; i++) {
            roundTrip(w);
            spin(0.1);
        }
        spin(1);
        NSRect frame = [w frame];
        CHECK(NSEqualRects(frame, settled), "the frame stays put through the round trips (%s, settled %s)",
              NSStringFromRect(frame).UTF8String, NSStringFromRect(settled).UTF8String);
        CHECK(resizes == 0, "no further resize once settled (%d)", resizes);
    }
    return failures != 0;
}
