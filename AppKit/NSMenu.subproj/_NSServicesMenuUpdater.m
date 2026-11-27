/*
 This file is part of Darling.

 Copyright (C) 2026 Darling Developers

 Darling is free software: you can redistribute it and/or modify
 it under the terms of the GNU General Public License as published by
 the Free Software Foundation, either version 3 of the License, or
 (at your option) any later version.

 Darling is distributed in the hope that it will be useful,
 but WITHOUT ANY WARRANTY; without even the implied warranty of
 MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE.  See the
 GNU General Public License for more details.

 You should have received a copy of the GNU General Public License
 along with Darling.  If not, see <http://www.gnu.org/licenses/>.
*/

// LOCAL PLACEHOLDER, not for upstream: the AppKit-private classes that build the
// Services menu. Chromium (and so Edge) looks them up by name at startup and stops
// with NOTREACHED() when they are missing (chrome_swizzle_services_menu_updater.mm),
// then replaces two methods of _NSServicesMenuUpdater to filter entries.
//
// Darling's Services menu is never filled with service entries, so there is nothing
// to populate or plug in: the methods do nothing, and no _NSServiceEntry is ever
// made. Only the method names Chromium's public source declares are provided; how
// AppKit implements them is unknown. Needs a maintainer decision (AGENTS.md section
// 10) before anything like this goes upstream.

#import <AppKit/NSMenu.h>

@interface _NSServiceEntry : NSObject
{
	NSString *_bundleIdentifier;
	NSString *_message;
}
- (NSString *)bundleIdentifier;
@end

@implementation _NSServiceEntry

- (NSString *)bundleIdentifier
{
	return _bundleIdentifier;
}

// Chromium reads it with valueForKey:@"message".
- (NSString *)message
{
	return _message;
}

- (void)dealloc
{
	[_bundleIdentifier release];
	[_message release];
	[super dealloc];
}

@end

@interface _NSServicesMenuUpdater : NSObject
- (void)populateMenu:(NSMenu *)menu withServiceEntries:(NSArray *)entries forDisplay:(BOOL)display;
- (void)plugMenu:(NSMenu *)menu intoMenu:(NSMenu *)parentMenu;
@end

@implementation _NSServicesMenuUpdater

- (void)populateMenu:(NSMenu *)menu withServiceEntries:(NSArray *)entries forDisplay:(BOOL)display
{
}

- (void)plugMenu:(NSMenu *)menu intoMenu:(NSMenu *)parentMenu
{
}

@end
