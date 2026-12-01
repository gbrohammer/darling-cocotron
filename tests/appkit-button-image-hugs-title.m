// Copyright (C) 2026 Darling Developers
//
// -[NSButton imageHugsTitle] (macOS 10.12): with YES, the image and the title are placed as one unit, the image
// next to the title, instead of the image at the edge imagePosition names and the title in the rest of the button.
// Microsoft Teams' notification service sets it on its toast buttons; the selector was missing, so the service
// died of an unrecognized selector exception whenever a meeting started.
//
// Checked (as on macOS 27.2.1): NO by default; the cell answers the getter and setter and keeps the value the button
// sets; an archived button keeps it (NSButtonFlags bit 0x20); drawn into a bitmap, a red image left of the title starts near the left
// edge with NO and, with YES, starts where the image, 2 points and the title centred as one unit begin.
// Prints PASS/FAIL lines; needs a display for the drawing check.
#import <AppKit/AppKit.h>

static int failures;
#define CHECK(cond, ...) do { if (cond) { printf("PASS: "); } else { printf("FAIL: "); failures++; } printf(__VA_ARGS__); printf("\n"); } while (0)

static NSImage *redImage(void)
{
	NSImage *image = [[NSImage alloc] initWithSize: NSMakeSize(15, 13)];
	[image lockFocus];
	[[NSColor colorWithCalibratedRed: 1 green: 0 blue: 0 alpha: 1] setFill];
	NSRectFill(NSMakeRect(0, 0, 15, 13));
	[image unlockFocus];
	return image;
}

// Columns of the red image, in the button's middle rows.
static void measure(NSButton *button, int *redMin, int *redMax)
{
	NSBitmapImageRep *rep = [button bitmapImageRepForCachingDisplayInRect: [button bounds]];
	[button cacheDisplayInRect: [button bounds] toBitmapImageRep: rep];
	*redMin = *redMax = -1;
	NSInteger w = [rep pixelsWide], h = [rep pixelsHigh];
	CGFloat scale = w / NSWidth([button bounds]);
	for (NSInteger y = h / 3; y < 2 * h / 3; y++)
		for (NSInteger x = 0; x < w; x++) {
			NSColor *c = [[rep colorAtX: x y: y] colorUsingColorSpace: [NSColorSpace sRGBColorSpace]];
			if (c != nil && [c redComponent] > 0.8 && [c greenComponent] < 0.25 && [c blueComponent] < 0.25) {
				int px = (int) (x / scale);
				if (*redMin < 0 || px < *redMin) *redMin = px;
				if (px > *redMax) *redMax = px;
			}
		}
}

int main(void)
{
	setvbuf(stdout, NULL, _IONBF, 0);
	@autoreleasepool {
		[NSApplication sharedApplication];
		NSButton *b = [NSButton buttonWithTitle: @"Join" target: nil action: nil];
		CHECK([b respondsToSelector: @selector(setImageHugsTitle:)] && [b respondsToSelector: @selector(imageHugsTitle)],
		      "NSButton answers imageHugsTitle and setImageHugsTitle:");
		CHECK([[b cell] respondsToSelector: @selector(imageHugsTitle)] && [[b cell] respondsToSelector: @selector(setImageHugsTitle:)],
		      "the cell answers them too");
		CHECK(![b imageHugsTitle], "NO by default");
		[b setImageHugsTitle: YES];
		CHECK([b imageHugsTitle] && [(id) [b cell] imageHugsTitle], "the button sets it on its cell");
		NSData *data = [NSKeyedArchiver archivedDataWithRootObject: b];
		NSButton *copy = [NSKeyedUnarchiver unarchiveObjectWithData: data];
		CHECK(copy != nil && [copy imageHugsTitle], "an archived button keeps it");

		NSWindow *window = [[NSWindow alloc] initWithContentRect: NSMakeRect(100, 100, 320, 60)
		                                               styleMask: NSWindowStyleMaskTitled
		                                                 backing: NSBackingStoreBuffered
		                                                   defer: NO];
		NSButton *button = [[NSButton alloc] initWithFrame: NSMakeRect(10, 15, 300, 30)];
		[button setTitle: @"Join"];
		[button setImage: redImage()];
		[button setImagePosition: NSImageLeft];
		[button setBezelStyle: NSBezelStyleRounded];
		[[window contentView] addSubview: button];

		int redMin, redMax;
		[button setImageHugsTitle: NO];
		measure(button, &redMin, &redMax);
		CHECK(redMin >= 0 && redMin < 30, "without it the image is at the left edge (image x %d..%d)", redMin, redMax);
		[button setImageHugsTitle: YES];
		measure(button, &redMin, &redMax);
		// the image, 2 points and the title, centred (macOS: image at 129 for a 26 point title)
		CGFloat titleWidth = ceil([[button attributedTitle] size].width);
		int expected = (int) floor((300 - (15 + 2 + titleWidth)) / 2);
		CHECK(redMin >= expected - 3 && redMin <= expected + 3, "with it the image starts with the centred unit (image x %d..%d, expected %d)",
		      redMin, redMax, expected);
	}
	if (failures)
		printf("FAILED %d\n", failures);
	else
		printf("ALL PASSED\n");
	return failures != 0;
}
