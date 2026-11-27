// Copyright (C) 2026 Darling Developers
//
// Layer-backed views that are siblings under a view without a layer (each the root of its own layer
// tree) are composited together in the window, in subview order, as on macOS: a view's layer that is
// transparent, or transparent in places, shows the views behind it there. Microsoft Teams' meeting
// window has such a pair: a native rendering view at the back, for call video, and the web content in
// front of it; the window showed neither while the view at the back covered the web content.
//
// A red view at the back and, in front of it, a view whose layer has no background and one green
// sublayer in the middle. Checked: the middle is green and a corner is red (the front tree is drawn
// over the back one and lets it through where it is transparent); with the green sublayer hidden,
// the middle is red (a front tree that draws nothing does not hide the back one); after the red view
// is brought to the front, the middle is red (the order follows the subviews).
//
// The pixels are read from the screen by a host program when PIXEL_GRAB names one (see
// appkit-subview-layer-order.m and quartzcore-metal-layer-plane-grab.py: window title, then
// "label x y" triples, here with --points: window points from the top-left corner; printing
// "pixel <label> RRGGBB").
// Without PIXEL_GRAB the window's views are rendered with -cacheDisplayInRect:toBitmapImageRep:,
// which on macOS composites the layers. Needs a display. Prints PASS/FAIL lines.
#import <AppKit/AppKit.h>
#import <QuartzCore/QuartzCore.h>
#include <math.h>
#include <stdio.h>
#include <stdlib.h>

static int failures;
static NSWindow *window;
static NSView *root, *back, *front;
static CALayer *green;
static NSString *const kTitle = @"sibling-layer-trees";

#define CHECK(cond, ...) do { if (cond) printf("PASS: "); else { printf("FAIL: "); failures++; } printf(__VA_ARGS__); printf("\n"); } while (0)

static void spin(double seconds)
{
	NSDate *until = [NSDate dateWithTimeIntervalSinceNow: seconds];
	while ([until timeIntervalSinceNow] > 0) {
		NSEvent *event = [NSApp nextEventMatchingMask: NSEventMaskAny untilDate: [NSDate dateWithTimeIntervalSinceNow: 0.05]
		                                       inMode: NSDefaultRunLoopMode dequeue: YES];
		if (event)
			[NSApp sendEvent: event];
	}
}

static CGColorRef color(double r, double g, double b)
{
	return CGColorCreateGenericRGB(r, g, b, 1);
}

// The colour at a point of the root view (points, top-left origin), as RRGGBB.
static unsigned pixelAt(int x, int y)
{
	const char *grab = getenv("PIXEL_GRAB");
	if (grab != NULL) {
		// The point in window points from the window's top-left corner (the helper scales them to pixels).
		NSPoint inWindow = [root convertPoint: NSMakePoint(x, NSHeight([root bounds]) - y) toView: nil];
		NSRect frame = [window frame];
		char command[1024];
		snprintf(command, sizeof command, "%s --points %g %s p %g %g", grab, NSWidth(frame), [kTitle UTF8String],
		         inWindow.x, NSHeight(frame) - inWindow.y);
		FILE *pipe = popen(command, "r");
		char line[256], label[64];
		unsigned value = 0xFFFFFFFF;
		while (pipe != NULL && fgets(line, sizeof line, pipe) != NULL) {
			unsigned v;
			if (sscanf(line, "pixel %63s %x", label, &v) == 2)
				value = v;
		}
		if (pipe != NULL)
			pclose(pipe);
		return value;
	}
	NSBitmapImageRep *rep = [root bitmapImageRepForCachingDisplayInRect: [root bounds]];
	[root cacheDisplayInRect: [root bounds] toBitmapImageRep: rep];
	NSColor *c = [[rep colorAtX: x y: y] colorUsingColorSpace: [NSColorSpace sRGBColorSpace]];
	return ((unsigned) lround([c redComponent] * 255) << 16) | ((unsigned) lround([c greenComponent] * 255) << 8) |
	       (unsigned) lround([c blueComponent] * 255);
}

// Mostly red, or mostly green: the channel that clearly dominates.
static BOOL isRed(unsigned v)
{
	return ((v >> 16) & 255) > 180 && ((v >> 8) & 255) < 90 && (v & 255) < 90;
}

static BOOL isGreen(unsigned v)
{
	return ((v >> 8) & 255) > 150 && ((v >> 16) & 255) < 90 && (v & 255) < 90;
}

int main(void)
{
	setvbuf(stdout, NULL, _IONBF, 0);
	@autoreleasepool {
		[NSApplication sharedApplication];
		[NSApp setActivationPolicy: NSApplicationActivationPolicyRegular];
		window = [[NSWindow alloc] initWithContentRect: NSMakeRect(200, 200, 200, 120)
		                                     styleMask: NSWindowStyleMaskTitled
		                                       backing: NSBackingStoreBuffered
		                                         defer: NO];
		[window setTitle: kTitle];
		root = [[NSView alloc] initWithFrame: NSMakeRect(0, 0, 200, 120)];
		[window setContentView: root];

		back = [[NSView alloc] initWithFrame: [root bounds]];
		[back setWantsLayer: YES];
		[[back layer] setBackgroundColor: color(1, 0, 0)];
		[root addSubview: back];

		front = [[NSView alloc] initWithFrame: [root bounds]];
		[front setWantsLayer: YES];
		green = [CALayer layer];
		[green setFrame: CGRectMake(60, 30, 80, 60)];
		[green setBackgroundColor: color(0, 1, 0)];
		[[front layer] addSublayer: green];
		[root addSubview: front];

		CHECK([root layer] == nil && [back layer] != nil && [front layer] != nil && [[front layer] superlayer] == nil,
		      "two layer trees under a view without a layer");

		[window makeKeyAndOrderFront: nil];
		[NSApp activateIgnoringOtherApps: YES];
		spin(1.5);

		unsigned middle = pixelAt(100, 60), corner = pixelAt(10, 10);
		CHECK(isGreen(middle), "the front tree is drawn over the back one (middle %06x)", middle);
		CHECK(isRed(corner), "the back tree shows where the front one is transparent (corner %06x)", corner);

		[CATransaction begin];
		[green setHidden: YES];
		[CATransaction commit];
		[front setNeedsDisplay: YES];
		spin(1);
		middle = pixelAt(100, 60);
		CHECK(isRed(middle), "a front tree that draws nothing does not hide the back one (middle %06x)", middle);

		[CATransaction begin];
		[green setHidden: NO];
		[CATransaction commit];
		[root addSubview: back positioned: NSWindowAbove relativeTo: front];
		spin(1);
		middle = pixelAt(100, 60);
		CHECK([[root subviews] lastObject] == back, "the red view is in front");
		CHECK(isRed(middle), "the order follows the subviews (middle %06x)", middle);
	}
	if (failures)
		printf("FAILED %d\n", failures);
	else
		printf("ALL PASSED\n");
	return failures != 0;
}
