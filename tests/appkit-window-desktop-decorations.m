/*
 Copyright (C) 2026 Darling Developers

 Licensed under the MIT license, the same as the rest of this project.
*/
// Darling-specific (no macOS counterpart): on a desktop without a global menu, where the main
// menu goes into the windows (+[NSWindow _usesInWindowMenuBar]), a window that hides its own
// title bar (titled, full-size content view, transparent title bar, hidden title: Microsoft
// Teams' main window) is decorated by the desktop like every other titled window:
//   - AppKit draws no close/miniaturize/zoom buttons of its own (they are not in the view tree);
//   - the window carries the main menu strip at its top, with the content view below it;
//   - no menu bar window appears along the top of the screen.
// On a desktop with a global menu it prints SKIP. The window stays for the number of seconds
// given as the argument (default 0), so that it can be looked at. Prints PASS/FAIL lines.
#import <AppKit/AppKit.h>
#include <stdio.h>
#include <stdlib.h>

static int failures;
#define CHECK(cond, ...) do { if (cond) printf("PASS "); else { printf("FAIL "); failures++; } printf(__VA_ARGS__); printf("\n"); } while (0)

static void spin(double seconds) {
    NSDate *until = [NSDate dateWithTimeIntervalSinceNow: seconds];
    while ([until timeIntervalSinceNow] > 0) {
        NSEvent *e = [NSApp nextEventMatchingMask: NSEventMaskAny untilDate: [NSDate dateWithTimeIntervalSinceNow: 0.05]
                                           inMode: NSDefaultRunLoopMode dequeue: YES];
        if (e)
            [NSApp sendEvent: e];
    }
}

static NSView *findView(NSView *view, NSString *className) {
    if ([NSStringFromClass([view class]) isEqualToString: className])
        return view;
    for (NSView *child in [view subviews]) {
        NSView *found = findView(child, className);
        if (found)
            return found;
    }
    return nil;
}

int main(int argc, char **argv) {
    setvbuf(stdout, NULL, _IONBF, 0);
    double seconds = argc > 1 ? atof(argv[1]) : 0;
    @autoreleasepool {
        [NSApplication sharedApplication];
        [NSApp setActivationPolicy: NSApplicationActivationPolicyRegular];

        NSMenu *main = [[NSMenu alloc] initWithTitle: @"Main"];
        for (NSString *title in @[@"App", @"Edit", @"View", @"Window", @"Help"]) {
            NSMenuItem *item = [main addItemWithTitle: title action: NULL keyEquivalent: @""];
            NSMenu *sub = [[NSMenu alloc] initWithTitle: title];
            [sub addItemWithTitle: [title stringByAppendingString: @" item"] action: NULL keyEquivalent: @""];
            [item setSubmenu: sub];
        }
        [NSApp setMainMenu: main];

        if (![(id) [NSWindow class] performSelector: @selector(_usesInWindowMenuBar)]) {
            printf("SKIP the desktop shows a global menu\n");
            return 0;
        }

        NSWindowStyleMask mask = NSWindowStyleMaskTitled | NSWindowStyleMaskClosable | NSWindowStyleMaskMiniaturizable |
                                 NSWindowStyleMaskResizable | NSWindowStyleMaskFullSizeContentView;
        NSWindow *w = [[NSWindow alloc] initWithContentRect: NSMakeRect(200, 200, 600, 400)
                                                  styleMask: mask
                                                    backing: NSBackingStoreBuffered
                                                      defer: NO];
        [w setTitle: @"desktop decorations test"];
        [w setTitlebarAppearsTransparent: YES];
        [w setTitleVisibility: NSWindowTitleHidden];
        NSView *content = [[NSView alloc] initWithFrame: NSMakeRect(0, 0, 600, 400)];
        [content setWantsLayer: YES];
        [[content layer] setBackgroundColor: CGColorCreateGenericRGB(0.2, 0.3, 0.6, 1)];
        [w setContentView: content];
        [w makeKeyAndOrderFront: nil];
        [NSApp activateIgnoringOtherApps: YES];
        spin(1);

        for (NSWindowButton kind = NSWindowCloseButton; kind <= NSWindowZoomButton; kind++)
            CHECK([[w standardWindowButton: kind] superview] == nil, "button %d not drawn by AppKit", (int) kind);
        CHECK([w hasMainMenu], "the window carries the main menu");
        NSView *frameView = [content superview];
        NSView *strip = findView(frameView, @"NSMainMenuView");
        CHECK(strip != nil && NSMaxY([strip frame]) == NSHeight([frameView bounds]),
              "the menu strip is at the top of the window (%s)", strip ? NSStringFromRect([strip frame]).UTF8String : "none");
        CHECK(strip != nil && NSMaxY([content frame]) <= NSMinY([strip frame]),
              "the content is below the strip (%s)", NSStringFromRect([content frame]).UTF8String);
        BOOL screenBar = NO;
        for (NSWindow *other in [NSApp windows])
            if ([NSStringFromClass([other class]) isEqualToString: @"NSMenuBarWindow"] && [other isVisible])
                screenBar = YES;
        CHECK(!screenBar, "no menu bar along the top of the screen");

        printf("READY %d\n", failures);
        spin(seconds);
    }
    return failures != 0;
}
