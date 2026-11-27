// Copyright (C) 2026 Darling Developers
//
// Key-value observers of a window's "visible" key hear when it is ordered in and out, as on macOS 27
// (makeKeyAndOrderFront: reports visible 0 -> 1, orderOut: 1 -> 0, orderFront: 0 -> 1; macOS also reports
// a transient 1 -> 0 -> 1 while ordering in, which is not required here). Microsoft Teams' web views
// observe it: one placed in a window while the window was hidden drew nothing after the window was shown.
// Prints PASS/FAIL lines, then ALL PASSED or FAILED n.
#import <AppKit/AppKit.h>
#include <stdio.h>

static int failures;
#define CHECK(cond, ...) do { if (cond) printf("PASS: "); else { printf("FAIL: "); failures++; } printf(__VA_ARGS__); printf("\n"); } while (0)

@interface Observer : NSObject
@property (nonatomic, retain) NSMutableArray *changes;
@end

@implementation Observer
- (void) observeValueForKeyPath: (NSString *) keyPath ofObject: (id) object change: (NSDictionary *) change
                        context: (void *) context {
	[self.changes addObject: [NSString stringWithFormat: @"%@->%@", change[NSKeyValueChangeOldKey], change[NSKeyValueChangeNewKey]]];
}
@end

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

int main(void)
{
	setvbuf(stdout, NULL, _IONBF, 0);
	@autoreleasepool {
		[NSApplication sharedApplication];
		[NSApp setActivationPolicy: NSApplicationActivationPolicyRegular];
		NSWindow *window = [[NSWindow alloc] initWithContentRect: NSMakeRect(200, 200, 400, 300)
		                                               styleMask: NSWindowStyleMaskTitled
		                                                 backing: NSBackingStoreBuffered
		                                                   defer: NO];
		Observer *observer = [Observer new];
		observer.changes = [NSMutableArray array];
		[window addObserver: observer forKeyPath: @"visible"
		            options: NSKeyValueObservingOptionOld | NSKeyValueObservingOptionNew context: NULL];
		spin(0.3);
		CHECK([observer.changes count] == 0, "nothing reported while the window stays hidden (%s)",
		      [[observer.changes componentsJoinedByString: @" "] UTF8String]);

		[observer.changes removeAllObjects];
		[window makeKeyAndOrderFront: nil];
		spin(1);
		CHECK([window isVisible] && [[observer.changes lastObject] isEqualToString: @"0->1"],
		      "makeKeyAndOrderFront: reports visible 0 -> 1 (%s)", [[observer.changes componentsJoinedByString: @" "] UTF8String]);

		[observer.changes removeAllObjects];
		[window orderOut: nil];
		spin(0.5);
		CHECK(![window isVisible] && [[observer.changes lastObject] isEqualToString: @"1->0"],
		      "orderOut: reports visible 1 -> 0 (%s)", [[observer.changes componentsJoinedByString: @" "] UTF8String]);

		[observer.changes removeAllObjects];
		[window orderFront: nil];
		spin(0.5);
		CHECK([window isVisible] && [[observer.changes lastObject] isEqualToString: @"0->1"],
		      "orderFront: reports visible 0 -> 1 (%s)", [[observer.changes componentsJoinedByString: @" "] UTF8String]);

		[window removeObserver: observer forKeyPath: @"visible"];
	}
	if (failures)
		printf("FAILED %d\n", failures);
	else
		printf("ALL PASSED\n");
	return failures != 0;
}
