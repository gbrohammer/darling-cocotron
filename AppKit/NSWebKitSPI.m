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

// Private AppKit methods that WebKit calls without checking that they exist. Each is
// declared in WebKit's open source (Source/WebCore/PAL/pal/spi/mac/*SPI.h and
// Source/WebKit/Platform/spi/mac/AppKitSPI.h); what the callers expect is read from
// their call sites there. Where the behaviour can be observed on macOS, the comment
// says so. Darling lacks the features some of them belong to (inline text completion,
// grammar checking, Quick Look menus, cell state animations); those do nothing and
// return what the caller treats as "not available".

#include <dlfcn.h>
#import <AppKit/AppKit.h>
#import <AppKit/NSAccessibilityRemoteUIElement.h>
#import <objc/runtime.h>
#include <dispatch/dispatch.h>
#include <stdatomic.h>

// MARK: - Events

@implementation NSMenu (WebKitSPI)

// The kind of menu an event asks for. Observed on macOS 27.2.1: 1 (a context menu) for a
// right mouse down and for a left mouse down with Control; 0 for any other event (also
// mouse ups, other buttons, moves, drags, keys) and for nil. WebKit sends it for every
// mouse event it converts.
+ (NSInteger) menuTypeForEvent: (NSEvent *) event {
    if (event == nil)
        return 0;
    switch ([event type]) {
    case NSEventTypeRightMouseDown:
        return 1;
    case NSEventTypeLeftMouseDown:
        return ([event modifierFlags] & NSEventModifierFlagControl) ? 1 : 0;
    default:
        return 0;
    }
}

@end

@implementation NSEvent (WebKitSPI)

// Scrolling deltas before the system's acceleration curve. Darling does not accelerate
// scrolling, so they are the scrolling deltas.
- (CGFloat) _unacceleratedScrollingDeltaX {
    return [self scrollingDeltaX];
}

- (CGFloat) _unacceleratedScrollingDeltaY {
    return [self scrollingDeltaY];
}

// How many scroll events a fling has produced so far; Darling's events carry no count.
- (NSInteger) _scrollCount {
    return 0;
}

@end

@implementation NSCursor (WebKitSPI)

// Hides the cursor until the pointer moves (WebKit calls it when typing starts).
+ (void) hideUntilChanged {
    [NSCursor setHiddenUntilMouseMoves: YES];
}

@end

// MARK: - Application and windows

@implementation NSApplication (WebKitSPI)

// Speaks the string ("Speak" in a web view's context menu). Darling has no speech
// synthesizer behind AppKit, so nothing is spoken.
- (void) speakString: (NSString *) string {
}

// The cursor a cursor rect has set and still owns, if any; WebKit leaves the cursor alone
// while there is one. Darling's cursor rects set the cursor without keeping ownership.
- (NSCursor *) _cursorRectCursor {
    return nil;
}

// Recomputes whether the app can quit without asking; Darling has no sudden termination.
- (void) _updateCanQuitQuietlyAndSafely {
}

@end

static char sharesParentFirstResponderKey, titlebarAlphaKey;

@implementation NSWindow (WebKitSPIFullScreen)

// Enter and leave full screen (WebKit's element full screen), as -toggleFullScreen: does
// when the window is not (or is) in full screen already.
- (void) enterFullScreenMode: (id) sender {
    if (!([self styleMask] & NSWindowStyleMaskFullScreen))
        [self toggleFullScreen: sender];
}

- (void) exitFullScreenMode: (id) sender {
    if ([self styleMask] & NSWindowStyleMaskFullScreen)
        [self toggleFullScreen: sender];
}

// Where the window is ordered among its parent's children; WebKit compares it with the
// popover priority (20) to tell a popover's window. Darling's child windows have none.
- (NSInteger) _childWindowOrderingPriority {
    return 0;
}

// Whether a child window shares its parent's first responder (WebKit's date picker).
// Kept; Darling's child windows have their own first responder.
- (void) _setSharesParentFirstResponder: (BOOL) shares {
    objc_setAssociatedObject(self, &sharesParentFirstResponderKey, shares ? @YES : nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
}

// The title bar's opacity during a full-screen transition. Kept; the title bar is drawn
// by the window manager.
- (void) setTitlebarAlphaValue: (CGFloat) value {
    objc_setAssociatedObject(self, &titlebarAlphaKey, @(value), OBJC_ASSOCIATION_RETAIN_NONATOMIC);
}

- (CGFloat) titlebarAlphaValue {
    NSNumber *value = objc_getAssociatedObject(self, &titlebarAlphaKey);
    return value != nil ? [value doubleValue] : 1.0;
}

@end

@implementation NSMenuItem (WebKitSPI)

// Quick Look's menu item for an immediate action (force click): a new QLPreviewMenuItem
// each time (observed on macOS), from QuickLookUI, which AppKit does not link against.
+ (id) standardQuickLookMenuItem {
    static Class itemClass;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        if (dlopen("/System/Library/Frameworks/QuickLookUI.framework/QuickLookUI", RTLD_LAZY | RTLD_GLOBAL) == NULL)
            NSLog(@"standardQuickLookMenuItem: cannot load QuickLookUI: %s", dlerror());
        itemClass = NSClassFromString(@"QLPreviewMenuItem");
    });
    return [[[itemClass alloc] init] autorelease];
}

@end

// MARK: - Text checking

@implementation NSSpellChecker (WebKitSPI)

// Whether text fields complete words inline as the user types (a macOS 15 feature).
+ (BOOL) isAutomaticInlineCompletionEnabled {
    return NO;
}

// Asks the chosen spell server to start; Darling's spell checker needs no preflight.
- (void) _preflightChosenSpellServer {
}

// The candidate to show inline among those found; none, as inline completion is off.
- (NSTextCheckingResult *) completionCandidateFromCandidates: (NSArray<NSTextCheckingResult *> *) candidates {
    return nil;
}

// Whether a space typed automatically before string is removed (for punctuation in
// French, for example). Darling does not insert such spaces.
- (BOOL) deletesAutospaceBeforeString: (NSString *) string language: (NSString *) language {
    return NO;
}

// The language of the words in range, as the orthography detected for the text gives it.
- (NSString *) languageForWordRange: (NSRange) range inString: (NSString *) string orthography: (NSOrthography *) orthography {
    return [orthography dominantLanguage];
}

// Grammar checking in the background: the handler gets the request's sequence number
// and the problems found. Darling has no grammar checker, so it gets no problems,
// asynchronously as from a real check.
- (NSInteger) requestGrammarCheckingOfString: (NSString *) stringToCheck
                                       range: (NSRange) range
                                    language: (NSString *) language
                                     options: (NSDictionary<NSString *, id> *) options
                           completionHandler: (void (^)(NSInteger sequenceNumber, NSArray<NSTextCheckingResult *> *results)) completionHandler {
    static _Atomic NSInteger lastSequenceNumber;
    NSInteger sequenceNumber = ++lastSequenceNumber;
    if (completionHandler != nil) {
        void (^handler)(NSInteger, NSArray<NSTextCheckingResult *> *) = [completionHandler copy];
        dispatch_async(dispatch_get_global_queue(DISPATCH_QUEUE_PRIORITY_DEFAULT, 0), ^{
            handler(sequenceNumber, [NSArray array]);
            [handler release];
        });
    }
    return sequenceNumber;
}

@end

// MARK: - Pasteboard

@implementation NSPasteboard (WebKitSPI)

// The data for type as it was written, without converting from another type; Darling's
// pasteboard keeps data as written.
- (NSData *) _dataWithoutConversionForType: (NSString *) type securityScoped: (BOOL) securityScoped {
    return [self dataForType: type];
}

// When the pasteboard's contents are to be cleared (WebKit sets it for data written by a
// page). Darling's pasteboards do not expire; the request is accepted.
- (BOOL) _setExpirationDate: (NSDate *) date {
    return YES;
}

@end

// MARK: - Cells (form controls drawn by WebCore)

static char fallbackScaleKey, fallbackPresentationStateKey, centeredLookKey;

@implementation NSCell (WebKitSPI)

// The backing scale factor and active state a cell draws with when it has no window
// (WebCore draws form controls into bitmaps). Kept for the cell; Darling's cells draw at
// the context's scale.
- (CGFloat) _fallbackBackingScaleFactor {
    NSNumber *value = objc_getAssociatedObject(self, &fallbackScaleKey);
    return value != nil ? [value doubleValue] : 1.0;
}

- (void) _setFallbackBackingScaleFactor: (CGFloat) factor {
    objc_setAssociatedObject(self, &fallbackScaleKey, @(factor), OBJC_ASSOCIATION_RETAIN_NONATOMIC);
}

- (NSInteger) _fallbackBezelPresentationState {
    return [objc_getAssociatedObject(self, &fallbackPresentationStateKey) integerValue];
}

- (void) _setFallbackBezelPresentationState: (NSInteger) state {
    objc_setAssociatedObject(self, &fallbackPresentationStateKey, @(state), OBJC_ASSOCIATION_RETAIN_NONATOMIC);
}

@end

@implementation NSButtonCell (WebKitSPI)

// State and highlight changes with the system's animation (checkboxes, switches). Darling
// does not animate cells: the change is made at once, and no animation is ever running,
// so WebCore never asks for an animation frame.
- (void) _setState: (NSInteger) value animated: (BOOL) animated {
    [self setState: value];
}

- (void) _setHighlighted: (BOOL) flag animated: (BOOL) animated {
    [self setHighlighted: flag];
}

- (BOOL) _stateAnimationRunning {
    return NO;
}

- (void) _renderCurrentAnimationFrameInContext: (CGContextRef) context atLocation: (NSPoint) where {
}

@end

@implementation NSSearchFieldCell (WebKitSPI)

// Whether the placeholder and search button are centred while the field is empty and not
// being edited. Kept; Darling draws them at the leading edge.
- (BOOL) centeredLook {
    return [objc_getAssociatedObject(self, &centeredLookKey) boolValue];
}

- (void) setCenteredLook: (BOOL) centered {
    objc_setAssociatedObject(self, &centeredLookKey, @(centered), OBJC_ASSOCIATION_RETAIN_NONATOMIC);
}

@end

// MARK: - Images

@implementation NSImage (WebKitSPI)

// A symbol image from the system's private symbols; Darling has one set of symbols.
+ (instancetype) imageWithPrivateSystemSymbolName: (NSString *) name accessibilityDescription: (NSString *) description {
    return [self imageWithSystemSymbolName: name accessibilityDescription: description];
}

// Draws into the image with the given rect, context and hints; Darling's images draw with
// their own context, so this is -lockFocusFlipped:.
- (void) lockFocusWithRect: (NSRect) rect context: (NSGraphicsContext *) context hints: (NSDictionary *) hints flipped: (BOOL) flipped {
    [self lockFocusFlipped: flipped];
}

@end

// MARK: - Accessibility

@implementation NSAccessibilityRemoteUIElement (WebKitSPI)

// The counterpart of +registerRemoteUIProcessIdentifier:. Darling does not connect
// processes' accessibility trees, so there is nothing to unregister.
+ (void) unregisterRemoteUIProcessIdentifier: (pid_t) processIdentifier {
}

@end
