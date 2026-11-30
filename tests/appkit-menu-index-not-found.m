/*
 * Copyright (C) 2026 Lubos Dolezel
 *
 * Every -[NSMenu indexOfItem...] method answers -1 for an item that is not in
 * the menu, -indexOfItem: included (not NSNotFound), and -removeItemAtIndex:
 * with -1 removes nothing, while any other index outside the menu raises
 * NSRangeException. Observed on macOS 27.2.1. Microsoft Teams removes its
 * menu bar presence item with "if index != -1 { removeItemAtIndex(index) }".
 *
 * Usage: appkit-menu-index-not-found
 * Prints PASS/FAIL lines; exit status 1 on failure. No ARC.
 */
#import <AppKit/AppKit.h>
#include <stdio.h>

static int failures;

static void expect(BOOL ok, const char *what)
{
	printf("%s %s\n", ok ? "PASS" : "FAIL", what);
	if (!ok)
		failures++;
}

static BOOL raisesRange(NSMenu *menu, NSInteger index)
{
	@try {
		[menu removeItemAtIndex: index];
	} @catch (NSException *e) {
		return [[e name] isEqualToString: NSRangeException];
	}
	return NO;
}

int main(void)
{
	NSAutoreleasePool *pool = [[NSAutoreleasePool alloc] init];
	[NSApplication sharedApplication];

	NSMenu *menu = [[[NSMenu alloc] initWithTitle: @"m"] autorelease];
	NSMenuItem *a = [menu addItemWithTitle: @"a" action: @selector(copy:) keyEquivalent: @""];
	[a setTag: 5];
	[a setRepresentedObject: @"r"];
	[a setTarget: menu];
	NSMenuItem *s = [menu addItemWithTitle: @"s" action: NULL keyEquivalent: @""];
	NSMenu *sub = [[[NSMenu alloc] initWithTitle: @"sub"] autorelease];
	[s setSubmenu: sub];
	NSMenuItem *outside = [[[NSMenuItem alloc] initWithTitle: @"x" action: NULL keyEquivalent: @""] autorelease];

	expect([menu indexOfItem: a] == 0, "indexOfItem: finds an item");
	expect([menu indexOfItem: outside] == -1, "indexOfItem: of an item elsewhere is -1");
	expect([menu indexOfItem: nil] == -1, "indexOfItem: of nil is -1");
	expect([menu indexOfItemWithTag: 99] == -1, "indexOfItemWithTag: of a missing tag is -1");
	expect([menu indexOfItemWithTitle: @"zz"] == -1, "indexOfItemWithTitle: of a missing title is -1");
	expect([menu indexOfItemWithRepresentedObject: @"zz"] == -1, "indexOfItemWithRepresentedObject: missing is -1");
	expect([menu indexOfItemWithSubmenu: sub] == 1, "indexOfItemWithSubmenu: finds the submenu");
	expect([menu indexOfItemWithTarget: nil andAction: @selector(paste:)] == -1, "indexOfItemWithTarget:andAction: missing is -1");

	@try {
		[menu removeItemAtIndex: -1];
		expect([menu numberOfItems] == 2, "removeItemAtIndex: -1 removes nothing");
	} @catch (NSException *e) {
		expect(NO, "removeItemAtIndex: -1 does not raise");
	}
	expect(raisesRange(menu, 2), "removeItemAtIndex: past the end raises NSRangeException");
	expect(raisesRange(menu, -2), "removeItemAtIndex: -2 raises NSRangeException");
	expect([menu numberOfItems] == 2, "nothing was removed");

	[pool release];
	return failures ? 1 : 0;
}
