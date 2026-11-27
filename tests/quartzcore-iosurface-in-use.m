// IOSurfaceIsInUse of a surface that is the contents of a layer: in use while a layer of a window shows it,
// not for a layer in no window (both observed on macOS 27.2.1), and free again once the layer shows another
// surface (Darling; the macOS test window was never composited, see CALayer.m updateSurfaceUse), so that a
// producer that recycles surfaces (Chromium's software compositor) never paints into the one on screen.
// Prints PASS/FAIL lines.
#import <AppKit/AppKit.h>
#import <IOSurface/IOSurface.h>
#import <QuartzCore/QuartzCore.h>
#include <stdio.h>

static int failures;
#define CHECK(cond, ...) do { if (cond) printf("PASS "); else { printf("FAIL "); failures++; } printf(__VA_ARGS__); printf("\n"); } while (0)

static IOSurfaceRef make(void) {
    return IOSurfaceCreate((CFDictionaryRef) @{ (id) kIOSurfaceWidth: @64, (id) kIOSurfaceHeight: @64,
        (id) kIOSurfaceBytesPerElement: @4, (id) kIOSurfacePixelFormat: @((uint32_t) 'BGRA') });
}

static void spin(double s) { [[NSRunLoop currentRunLoop] runUntilDate: [NSDate dateWithTimeIntervalSinceNow: s]]; }

int main(void) {
    setvbuf(stdout, NULL, _IONBF, 0);
    @autoreleasepool {
        [NSApplication sharedApplication];
        NSWindow *w = [[NSWindow alloc] initWithContentRect: NSMakeRect(100, 100, 200, 200)
                                                  styleMask: NSWindowStyleMaskBorderless
                                                    backing: NSBackingStoreBuffered
                                                      defer: NO];
        w.contentView.wantsLayer = YES;
        [w orderFront: nil];
        CALayer *layer = [CALayer layer];
        layer.frame = CGRectMake(0, 0, 64, 64);
        [w.contentView.layer addSublayer: layer];
        IOSurfaceRef a = make(), b = make(), c = make();
        CHECK(!IOSurfaceIsInUse(a), "a fresh surface is not in use");
        layer.contents = (id) a;
        [CATransaction flush];
        spin(0.3);
        CHECK(IOSurfaceIsInUse(a), "the contents of a layer in a window are in use");
        CALayer *offscreen = [CALayer layer];
        offscreen.contents = (id) c;
        [CATransaction flush];
        spin(0.3);
        CHECK(!IOSurfaceIsInUse(c), "the contents of a layer in no window are not in use");
        layer.contents = (id) b;
        [CATransaction flush];
        spin(0.3);
        CHECK(IOSurfaceIsInUse(b), "the new contents are in use");
        CHECK(!IOSurfaceIsInUse(a), "the surface shown before is free again (Darling)");
        [layer removeFromSuperlayer];
        spin(0.3);
        CHECK(!IOSurfaceIsInUse(b), "a layer that left the window frees its surface (Darling)");
    }
    return failures != 0;
}
