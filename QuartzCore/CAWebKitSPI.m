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

// Private Core Animation methods that WebKit calls without checking that they exist.
// They are declared in WebKit's open source (Source/WebCore/PAL/pal/spi/cocoa/
// QuartzCoreSPI.h); what the callers expect is read from their call sites there
// (PlatformCALayerCocoa.mm, RemoteLayerTreeHost.mm, RemoteLayerBackingStore.mm,
// LayerHostingContext.mm, PlatformCAFiltersCocoa.mm).

#import <QuartzCore/QuartzCore.h>
#import <QuartzCore/CAContext.h>
#import <QuartzCore/CALayerHost.h>
#import <objc/runtime.h>
#include <mach/mach.h>
#include <string.h>

@interface CALayer (WebKitSPIInternal)
- (void) setContentsChanged;
@end

static char sortsSublayersKey, usesWebKitBehaviorKey, inheritsTimingKey, contentsDirtyRectKey;

@implementation CALayer (WebKitSPI)

// Whether sublayers are drawn in zPosition order rather than in array order. Kept;
// Darling's renderer draws sublayers in array order, which is what WebKit's flattened
// layers (the case where it sets NO) expect, and WebKit gives sorted layers distinct
// positions in the array as well.
- (BOOL) sortsSublayers {
    NSNumber *value = objc_getAssociatedObject(self, &sortsSublayersKey);
    return value != nil ? [value boolValue] : YES;
}

- (void) setSortsSublayers: (BOOL) sorts {
    objc_setAssociatedObject(self, &sortsSublayersKey, @(sorts), OBJC_ASSOCIATION_RETAIN_NONATOMIC);
}

// A switch WebKit turns on for its layers to get WebKit-specific Core Animation
// behaviour; Darling has one behaviour.
- (BOOL) usesWebKitBehavior {
    return [objc_getAssociatedObject(self, &usesWebKitBehaviorKey) boolValue];
}

- (void) setUsesWebKitBehavior: (BOOL) uses {
    objc_setAssociatedObject(self, &usesWebKitBehaviorKey, @(uses), OBJC_ASSOCIATION_RETAIN_NONATOMIC);
}

// Whether the layer's animations take their time from the superlayer's. Kept.
- (BOOL) inheritsTiming {
    NSNumber *value = objc_getAssociatedObject(self, &inheritsTimingKey);
    return value != nil ? [value boolValue] : YES;
}

- (void) setInheritsTiming: (BOOL) inherits {
    objc_setAssociatedObject(self, &inheritsTimingKey, @(inherits), OBJC_ASSOCIATION_RETAIN_NONATOMIC);
}

// The part of the contents that was drawn again since they were last shown. WebKit draws
// into the same buffer and only reports the dirty rect, so the contents are marked
// changed: Darling's renderer then uploads them again (it keeps a texture per contents
// object otherwise).
- (CGRect) contentsDirtyRect {
    NSValue *value = objc_getAssociatedObject(self, &contentsDirtyRectKey);
    return value != nil ? [value rectValue] : CGRectNull;
}

- (void) setContentsDirtyRect: (CGRect) rect {
    objc_setAssociatedObject(self, &contentsDirtyRectKey, [NSValue valueWithRect: rect], OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    if (!CGRectIsEmpty(rect))
        [self setContentsChanged];
}

// The region being drawn during -drawInContext:, as a CGSRegion; NULL means the whole
// layer, which WebCore then paints.
- (void *) regionBeingDrawn {
    return NULL;
}

// Has the renderer read the value at keyPath again; WebCore uses it for "contents" after
// drawing into the same image.
- (void) reloadValueForKeyPath: (NSString *) keyPath {
    if ([keyPath isEqualToString: @"contents"])
        [self setContentsChanged];
}

@end

@implementation CAContext (WebKitSPI)

// Fences make a commit in another process wait for this one. Darling's remote contexts
// send each frame when it is drawn, so there is nothing to wait for: no fence port.
- (mach_port_t) createFencePort {
    return MACH_PORT_NULL;
}

- (void) setFencePort: (mach_port_t) port {
    if (port != MACH_PORT_NULL)
        mach_port_deallocate(mach_task_self(), port);
}

- (void) setFencePort: (mach_port_t) port commitHandler: (void (^)(void)) block {
    [self setFencePort: port];
    if (block != nil)
        block();
}

- (void) invalidateFences {
}

@end

static char preservesFlipKey, highFrameRateReasonKey;

@implementation CALayerHost (WebKitSPI)

// Whether the hosted tree keeps its own flipping. Kept.
- (BOOL) preservesFlip {
    return [objc_getAssociatedObject(self, &preservesFlipKey) boolValue];
}

- (void) setPreservesFlip: (BOOL) preserves {
    objc_setAssociatedObject(self, &preservesFlipKey, @(preserves), OBJC_ASSOCIATION_RETAIN_NONATOMIC);
}

@end

// Why an animation or display link wants a high frame rate (ProMotion displays). Kept;
// Darling runs them at the display's rate.
@implementation CAAnimation (WebKitSPI)

- (uint32_t) highFrameRateReason {
    return (uint32_t) [objc_getAssociatedObject(self, &highFrameRateReasonKey) unsignedIntValue];
}

- (void) setHighFrameRateReason: (uint32_t) reason {
    objc_setAssociatedObject(self, &highFrameRateReasonKey, @(reason), OBJC_ASSOCIATION_RETAIN_NONATOMIC);
}

@end

@implementation CADisplayLink (WebKitSPI)

- (uint32_t) highFrameRateReason {
    return (uint32_t) [objc_getAssociatedObject(self, &highFrameRateReasonKey) unsignedIntValue];
}

- (void) setHighFrameRateReason: (uint32_t) reason {
    objc_setAssociatedObject(self, &highFrameRateReasonKey, @(reason), OBJC_ASSOCIATION_RETAIN_NONATOMIC);
}

@end

@implementation CATransaction (WebKitSPI)

// Turns off an assertion that implicit transactions begin on the main thread; Darling has
// no such assertion.
+ (void) setDisableImplicitTransactionMainThreadAssert: (BOOL) disable {
}

@end

// A colour matrix for a CAFilter (WebCore's CSS filters: sepia, invert, opacity, ...).
typedef struct CAColorMatrix {
    float m11, m12, m13, m14, m15;
    float m21, m22, m23, m24, m25;
    float m31, m32, m33, m34, m35;
    float m41, m42, m43, m44, m45;
} CAColorMatrix;

@implementation NSValue (CADetails)

+ (NSValue *) valueWithCAColorMatrix: (CAColorMatrix) matrix {
    return [NSValue valueWithBytes: &matrix objCType: @encode(CAColorMatrix)];
}

- (CAColorMatrix) CAColorMatrixValue {
    CAColorMatrix matrix = { 0 };
    if (strcmp([self objCType], @encode(CAColorMatrix)) == 0)
        [self getValue: &matrix];
    return matrix;
}

@end

static char preferredFrameRateRangeKey;

@implementation CAAnimation (FrameRateRange)

// macOS 12: the frame rates the animation would like to run at. Kept; Darling runs
// animations at the display's rate. The default is CAFrameRateRangeDefault (all zero).
- (CAFrameRateRange) preferredFrameRateRange {
    NSValue *value = objc_getAssociatedObject(self, &preferredFrameRateRangeKey);
    CAFrameRateRange range = CAFrameRateRangeDefault;
    if (value != nil)
        [value getValue: &range];
    return range;
}

- (void) setPreferredFrameRateRange: (CAFrameRateRange) range {
    objc_setAssociatedObject(self, &preferredFrameRateRangeKey,
                             [NSValue valueWithBytes: &range objCType: @encode(CAFrameRateRange)],
                             OBJC_ASSOCIATION_RETAIN_NONATOMIC);
}

@end
