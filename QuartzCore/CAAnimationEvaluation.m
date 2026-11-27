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

// What a layer shows at a given time: its model value for a key, with every
// animation of the layer that animates that key applied on top, in the order the
// animations were added (CAAnimation, CAMediaTiming and CAPropertyAnimation
// documentation):
//
// - Timing (CAMediaTiming): an animation's local time is (parent time - beginTime) *
//   speed + timeOffset. It is active for duration * repeatCount (or repeatDuration),
//   twice as long per repeat when it autoreverses. Before that it shows its start
//   only when it fills backwards, after that its end only when it fills forwards;
//   otherwise it shows nothing. The children of a group run on the group's local time.
// - Values: a basic animation goes from fromValue to toValue (by: relative to either,
//   or to the value underneath when only one is given); a keyframe animation through
//   its values. A non-additive animation replaces the value underneath, an additive
//   one is added to it.
// - Value functions turn the animated numbers into a transform; the numbers are
//   interpolated, then the function is applied.
//
// Observed on macOS 27.2.1 (notes/macos-observations/ca-animation-composition.md in the
// mac-teams project; test: tests/quartzcore-animation-composition-render.m):
// - Additive transform animations compose as CATransform3DConcat(value, underneath):
//   the value of the animation added last acts on the layer's points first. A model
//   translation (7,7) with additive translate (0,100) then scale 2 presents scale 2 and
//   translation (7,107).
// - WebKit's structure (a group of infinite duration holding a non-additive identity
//   base animation, then groups of additive animations with value functions) presents
//   the interpolated translation, and the end value once the inner animation is over
//   (fill both).
//
// GUESS: transform values given as matrices (no value function) are interpolated
// element by element; Core Animation decomposes them, which differs for rotations.
// GUESS: cumulative animations and repeatDuration together with repeatCount are not
// covered; a basic animation without a timing function keeps the default (ease) curve
// that this renderer always gave it.

#import <Foundation/Foundation.h>
#import <QuartzCore/CAAnimation.h>
#import <QuartzCore/CAMediaTimingFunction.h>
#import <QuartzCore/CASpringAnimation.h>
#import <QuartzCore/CAValueFunction.h>
#include <float.h>
#include <math.h>
#import "CAAnimationEvaluation.h"

@interface CAMediaTimingFunction (Solver)
- (float) _solveForInput: (float) input;
@end

@interface CASpringAnimation (Progress)
- (CGFloat) _springProgressAtTime: (CFTimeInterval) time;
@end

// A value being animated: up to 16 numbers (a scalar, a point or size, a rect, a
// transform matrix, or the inputs of a value function).
typedef struct {
    NSUInteger count;
    double v[16];
} Value;

enum Kind { KindFloat, KindPoint, KindRect, KindTransform };

static enum Kind kindOfKey(NSString *key) {
    if ([key isEqualToString: @"transform"] || [key isEqualToString: @"sublayerTransform"])
        return KindTransform;
    if ([key isEqualToString: @"bounds"] || [key isEqualToString: @"contentsRect"] ||
        [key isEqualToString: @"contentsCenter"] || [key isEqualToString: @"frame"])
        return KindRect;
    if ([key isEqualToString: @"position"] || [key isEqualToString: @"anchorPoint"])
        return KindPoint;
    return KindFloat;
}

static Value transformValue(CATransform3D t) {
    Value value = { .count = 16 };
    const CGFloat *m = &t.m11;
    for (int i = 0; i < 16; i++)
        value.v[i] = m[i];
    return value;
}

static CATransform3D transformOfValue(const Value *value) {
    CATransform3D t = CATransform3DIdentity;
    if (value->count != 16)
        return t;
    CGFloat *m = &t.m11;
    for (int i = 0; i < 16; i++)
        m[i] = value->v[i];
    return t;
}

// The numbers of an animation value: a number, an array of numbers (value function
// inputs), or an NSValue of a point, size, rect or transform. NO for anything else.
static BOOL valueOfObject(id object, Value *value) {
    if ([object isKindOfClass: [NSNumber class]]) {
        value->count = 1;
        value->v[0] = [object doubleValue];
        return YES;
    }
    if ([object isKindOfClass: [NSArray class]]) {
        NSUInteger count = MIN([(NSArray *) object count], (NSUInteger) 16);
        value->count = count;
        for (NSUInteger i = 0; i < count; i++)
            value->v[i] = [[object objectAtIndex: i] doubleValue];
        return count > 0;
    }
    if (![object isKindOfClass: [NSValue class]])
        return NO;
    const char *type = [object objCType];
    if (strstr(type, "CATransform3D") != NULL) {
        *value = transformValue([object CATransform3DValue]);
        return YES;
    }
    if (strstr(type, "CGRect") != NULL || strstr(type, "NSRect") != NULL) {
        CGRect r = [object rectValue];
        *value = (Value) { .count = 4, .v = { r.origin.x, r.origin.y, r.size.width, r.size.height } };
        return YES;
    }
    if (strstr(type, "CGPoint") != NULL || strstr(type, "NSPoint") != NULL) {
        CGPoint p = [object pointValue];
        *value = (Value) { .count = 2, .v = { p.x, p.y } };
        return YES;
    }
    if (strstr(type, "CGSize") != NULL || strstr(type, "NSSize") != NULL) {
        CGSize s = [object sizeValue];
        *value = (Value) { .count = 2, .v = { s.width, s.height } };
        return YES;
    }
    return NO;
}

static Value lerp(const Value *a, const Value *b, double fraction) {
    Value result = *a;
    NSUInteger count = MIN(a->count, b->count);
    for (NSUInteger i = 0; i < count; i++)
        result.v[i] = a->v[i] + (b->v[i] - a->v[i]) * fraction;
    return result;
}

static Value sum(const Value *a, const Value *b) {
    Value result = *a;
    NSUInteger count = MIN(a->count, b->count);
    for (NSUInteger i = 0; i < count; i++)
        result.v[i] = a->v[i] + b->v[i];
    return result;
}

static Value difference(const Value *a, const Value *b) {
    Value result = *a;
    NSUInteger count = MIN(a->count, b->count);
    for (NSUInteger i = 0; i < count; i++)
        result.v[i] = a->v[i] - b->v[i];
    return result;
}

static double input(const Value *value, NSUInteger index, double fallback) {
    return index < value->count ? value->v[index] : fallback;
}

// The transform a value function makes of its (interpolated) inputs. A translate or
// scale takes three numbers (a missing one is 0, or 1 for a scale); the functions of
// one axis and the rotations take one.
static CATransform3D applyValueFunction(NSString *name, const Value *in) {
    if ([name isEqualToString: kCAValueFunctionTranslate])
        return CATransform3DMakeTranslation(input(in, 0, 0), input(in, 1, 0), input(in, 2, 0));
    if ([name isEqualToString: kCAValueFunctionTranslateX])
        return CATransform3DMakeTranslation(input(in, 0, 0), 0, 0);
    if ([name isEqualToString: kCAValueFunctionTranslateY])
        return CATransform3DMakeTranslation(0, input(in, 0, 0), 0);
    if ([name isEqualToString: kCAValueFunctionTranslateZ])
        return CATransform3DMakeTranslation(0, 0, input(in, 0, 0));
    if ([name isEqualToString: kCAValueFunctionScale])
        return CATransform3DMakeScale(input(in, 0, 1), input(in, 1, 1), input(in, 2, 1));
    if ([name isEqualToString: kCAValueFunctionScaleX])
        return CATransform3DMakeScale(input(in, 0, 1), 1, 1);
    if ([name isEqualToString: kCAValueFunctionScaleY])
        return CATransform3DMakeScale(1, input(in, 0, 1), 1);
    if ([name isEqualToString: kCAValueFunctionScaleZ])
        return CATransform3DMakeScale(1, 1, input(in, 0, 1));
    if ([name isEqualToString: kCAValueFunctionRotateX])
        return CATransform3DMakeRotation(input(in, 0, 0), 1, 0, 0);
    if ([name isEqualToString: kCAValueFunctionRotateY])
        return CATransform3DMakeRotation(input(in, 0, 0), 0, 1, 0);
    if ([name isEqualToString: kCAValueFunctionRotateZ])
        return CATransform3DMakeRotation(input(in, 0, 0), 0, 0, 1);
    return CATransform3DIdentity;
}

// MARK: - Timing

static BOOL fillsBackwards(CAAnimation *animation) {
    NSString *mode = [animation fillMode];
    return [mode isEqualToString: kCAFillModeBackwards] || [mode isEqualToString: kCAFillModeBoth];
}

static BOOL fillsForwards(CAAnimation *animation) {
    NSString *mode = [animation fillMode];
    return [mode isEqualToString: kCAFillModeForwards] || [mode isEqualToString: kCAFillModeBoth];
}

static double simpleDuration(CAAnimation *animation) {
    double duration = [animation duration];
    // CAMediaTiming: a duration of 0 stands for the default of 0.25 s.
    return duration > 0 ? duration : 0.25;
}

// The length of the active interval in local time: every repeat, both ways when the
// animation autoreverses. Infinite for an infinite count or a huge duration.
static double activeDuration(CAAnimation *animation) {
    double cycle = simpleDuration(animation) * ([animation autoreverses] ? 2 : 1);
    if ([animation repeatDuration] > 0)
        return [animation repeatDuration];
    float count = [animation repeatCount];
    if (count == 0)
        count = 1;
    if (isinf(count) || count >= FLT_MAX)
        return INFINITY;
    return cycle * count;
}

typedef enum { PhaseBefore, PhaseActive, PhaseAfter } Phase;

// The local time of the animation at the parent time, before clipping to its active
// interval. A top-level animation whose beginTime is still 0 has not been started by
// the renderer yet (it sets beginTime on its first frame): it is at its start.
static double localTime(CAAnimation *animation, double parentTime, BOOL topLevel) {
    double begin = [animation beginTime];
    if (topLevel && begin <= 0)
        return [animation timeOffset];
    return (parentTime - begin) * [animation speed] + [animation timeOffset];
}

// Where in its simple duration the animation is at the parent time (0 to duration).
// NO when it shows nothing then: outside the active interval without filling there.
static BOOL simpleTime(CAAnimation *animation, double parentTime, BOOL topLevel, double *time, Phase *phase) {
    double local = localTime(animation, parentTime, topLevel);
    double active = activeDuration(animation);
    double duration = simpleDuration(animation);
    BOOL reverses = [animation autoreverses];

    if (local < 0) {
        if (!fillsBackwards(animation))
            return NO;
        *phase = PhaseBefore;
        *time = 0;
        return YES;
    }
    if (local >= active) {
        if (!fillsForwards(animation))
            return NO;
        *phase = PhaseAfter;
        // the end of the last cycle: back at the start when it autoreverses, unless the
        // repeat count stopped it halfway through a cycle
        double cycle = duration * (reverses ? 2 : 1);
        double within = fmod(active, cycle);
        if (within == 0)
            within = cycle;
        *time = reverses && within > duration ? 2 * duration - within : MIN(within, duration);
        return YES;
    }
    *phase = PhaseActive;
    double cycle = duration * (reverses ? 2 : 1);
    double within = isinf(cycle) || cycle >= DBL_MAX ? local : fmod(local, cycle);
    *time = reverses && within > duration ? 2 * duration - within : within;
    return YES;
}

// MARK: - Keyframes

// Copies the first `knots` key times into times when they are usable: every one a
// number in [0,1] and none smaller than the one before (a NaN is not a number in
// range). Anything else is ignored, as documented for CAKeyframeAnimation.keyTimes.
static BOOL copyUsableKeyTimes(NSArray *keyTimes, NSUInteger knots, double *times) {
    if ([keyTimes count] < knots || knots < 2)
        return NO;

    double previous = 0;
    for (NSUInteger i = 0; i < knots; i++) {
        double time = [[keyTimes objectAtIndex: i] doubleValue];
        if (!(time >= previous && time <= 1))
            return NO;
        times[i] = previous = time;
    }
    return YES;
}

// The index of the span of knot times that progress falls in: the last knot at or
// before progress starts the span, the first span when there is none, and there are
// `spans` spans.
static NSUInteger spanAtProgress(const double *times, NSUInteger spans, double progress) {
    NSUInteger index = 0;

    while (index + 1 < spans && times[index + 1] <= progress)
        index++;
    return index;
}

static double valueDistance(id a, id b) {
    Value va, vb;
    if (!valueOfObject(a, &va) || !valueOfObject(b, &vb))
        return 0;
    double total = 0;
    for (NSUInteger i = 0; i < MIN(va.count, vb.count); i++)
        total += (vb.v[i] - va.v[i]) * (vb.v[i] - va.v[i]);
    return sqrt(total);
}

enum { StackKnots = 32 };

// The two values a keyframe animation is between at `progress` (0 to 1, after the
// animation's own timing function) and how far through that span it is. Linear,
// discrete and paced modes are covered. NO, so that the animation shows nothing, for
// what is not: a path (the docs say values are then ignored), cubic modes, and fewer
// than two values.
//
// QUIRK: the documentation says little about key times that do not fit the values.
// Black-box observation of macOS 26.7.3 (tier 2): the key times are used as long as
// there are at least two numbers in [0,1] that never decrease, whatever the first and
// last are: before the first key time the first value is shown and after the last
// one the last value; with more key times than values, or fewer, only as many of the
// leading ones as there are knots are used (fewer than values: only the leading values
// take part); with no usable key times the knots are evenly spaced. A discrete
// animation takes one more key time than values, or just as many, in which case the
// last value is not reached before the end of the animation: the value of a span holds
// from its key time until the next.
// Test: the key time checks of tests/quartzcore-keyframe-animation-render.m
//
// GUESS: a paced animation ignores timingFunctions (the header says it ignores
// keyTimes and timingFunctions) but still gets the animation's own timingFunction.
static BOOL keyframeSpan(CAKeyframeAnimation *animation, double progress, id *from, id *to, double *fraction) {
    if ([animation path] != NULL)
        return NO;

    NSArray *values = [animation values];
    NSUInteger count = [values count];
    NSString *mode = [animation calculationMode];
    BOOL discrete = [mode isEqualToString: kCAAnimationDiscrete];
    BOOL paced = [mode isEqualToString: kCAAnimationPaced];

    if (count < 2 || (!discrete && !paced && ![mode isEqualToString: kCAAnimationLinear]))
        return NO;

    // Linear and paced animations have a knot per value, a discrete one a knot at the
    // start of every value and one at the end of the last.
    NSUInteger knots = discrete ? count + 1 : count;
    double stackTimes[StackKnots];
    double *times = knots <= StackKnots ? stackTimes : malloc(knots * sizeof(double));

    if (times == NULL)
        return NO;

    if (paced) {
        double total = 0;
        times[0] = 0;
        for (NSUInteger i = 1; i < count; i++) {
            total += valueDistance([values objectAtIndex: i - 1], [values objectAtIndex: i]);
            times[i] = total;
        }
        for (NSUInteger i = 1; i < count; i++)
            times[i] = total > 0 ? times[i] / total : (double) i / (count - 1);
    } else {
        NSArray *keyTimes = [animation keyTimes];
        NSUInteger used = MIN([keyTimes count], knots);

        if (copyUsableKeyTimes(keyTimes, used, times)) {
            knots = used;
        } else {
            for (NSUInteger i = 0; i < knots; i++)
                times[i] = (double) i / (knots - 1);
        }
    }

    if (discrete) {
        // the value of a span holds from its key time until the next
        *from = *to = [values objectAtIndex: spanAtProgress(times, knots - 1, progress)];
        *fraction = 0;
    } else if (progress <= times[0]) {
        *from = *to = [values objectAtIndex: 0];
        *fraction = 0;
    } else if (progress >= times[knots - 1]) {
        *from = *to = [values objectAtIndex: knots - 1];
        *fraction = 0;
    } else {
        NSUInteger index = spanAtProgress(times, knots - 1, progress);
        double start = times[index], end = times[index + 1];
        double local = end > start ? (progress - start) / (end - start) : 1;
        NSArray *functions = paced ? nil : [animation timingFunctions];

        if (index < [functions count])
            local = [[functions objectAtIndex: index] _solveForInput: local];
        *from = [values objectAtIndex: index];
        *to = [values objectAtIndex: index + 1];
        *fraction = local;
    }
    if (times != stackTimes)
        free(times);
    return YES;
}

// MARK: - Evaluation

// The value of a property animation at its simple time `time`, given the value
// underneath (for from-, to- or by-only basic animations). NO when it shows nothing.
static BOOL propertyAnimationValue(CAPropertyAnimation *animation, double time, Phase phase,
                                   const Value *underneath, Value *result)
{
    double duration = simpleDuration(animation);
    double progress = MIN(MAX(time / duration, 0.0), 1.0);
    NSString *function = [[animation valueFunction] name];

    if ([animation isKindOfClass: [CAKeyframeAnimation class]]) {
        CAKeyframeAnimation *keyframe = (CAKeyframeAnimation *) animation;
        if ([keyframe timingFunction] != nil)
            progress = [[keyframe timingFunction] _solveForInput: progress];
        id fromObject, toObject;
        double fraction;
        Value from, to;
        if (!keyframeSpan(keyframe, progress, &fromObject, &toObject, &fraction) ||
            !valueOfObject(fromObject, &from) || !valueOfObject(toObject, &to))
            return NO;
        *result = lerp(&from, &to, fraction);
    } else if ([animation isKindOfClass: [CABasicAnimation class]]) {
        CABasicAnimation *basic = (CABasicAnimation *) animation;
        if ([animation isKindOfClass: [CASpringAnimation class]])
            progress = [(CASpringAnimation *) animation _springProgressAtTime: MIN(MAX(time, 0.0), duration)];
        else {
            CAMediaTimingFunction *timing = [animation timingFunction];
            if (timing == nil)
                timing = [CAMediaTimingFunction functionWithName: kCAMediaTimingFunctionDefault];
            progress = [timing _solveForInput: progress];
        }

        Value from, to, by;
        BOOL hasFrom = valueOfObject([basic fromValue], &from);
        BOOL hasTo = valueOfObject([basic toValue], &to);
        BOOL hasBy = valueOfObject([basic byValue], &by);
        // An absent from or to is the value underneath; a value function's inputs have
        // no value underneath, so both ends must be given there (also through by).
        Value base = *underneath;
        if (function != nil && !((hasFrom && hasTo) || (hasFrom && hasBy) || (hasBy && hasTo)))
            return NO;
        if (hasFrom && hasTo) {
        } else if (hasFrom && hasBy) {
            to = sum(&from, &by);
        } else if (hasBy && hasTo) {
            from = difference(&to, &by);
        } else if (hasFrom) {
            to = base;
        } else if (hasTo) {
            from = base;
        } else if (hasBy) {
            from = base;
            to = sum(&base, &by);
        } else {
            return NO;
        }
        *result = lerp(&from, &to, progress);
    } else {
        return NO;
    }

    if (function != nil)
        *result = transformValue(applyValueFunction(function, result));
    return YES;
}

static void applyAnimation(CAAnimation *animation, NSString *key, enum Kind kind, double parentTime,
                           BOOL topLevel, Value *current)
{
    double time;
    Phase phase;

    if ([animation isKindOfClass: [CAAnimationGroup class]]) {
        if (!simpleTime(animation, parentTime, topLevel, &time, &phase))
            return;
        for (CAAnimation *child in [(CAAnimationGroup *) animation animations])
            applyAnimation(child, key, kind, time, NO, current);
        return;
    }
    if (![animation isKindOfClass: [CAPropertyAnimation class]] ||
        ![[(CAPropertyAnimation *) animation keyPath] isEqualToString: key])
        return;
    if (!simpleTime(animation, parentTime, topLevel, &time, &phase))
        return;

    CAPropertyAnimation *property = (CAPropertyAnimation *) animation;
    Value value;
    if (!propertyAnimationValue(property, time, phase, current, &value))
        return;
    if (value.count != current->count)
        return;
    if (![property isAdditive])
        *current = value;
    else if (kind == KindTransform)
        *current = transformValue(CATransform3DConcat(transformOfValue(&value), transformOfValue(current)));
    else
        *current = sum(current, &value);
}

// The model value with the layer's animations of `key` applied, in the order added.
static Value presentedValue(CALayer *layer, NSString *key, enum Kind kind, Value model, CFTimeInterval time) {
    for (NSString *animationKey in [layer animationKeys]) {
        CAAnimation *animation = [layer animationForKey: animationKey];
        if (animation != nil)
            applyAnimation(animation, key, kind, time, YES, &model);
    }
    return model;
}

CGFloat CALayerPresentedFloat(CALayer *layer, NSString *key, CFTimeInterval time) {
    Value model = { .count = 1, .v = { [[layer valueForKey: key] doubleValue] } };
    if ([[layer animationKeys] count] == 0)
        return model.v[0];
    return presentedValue(layer, key, KindFloat, model, time).v[0];
}

CGPoint CALayerPresentedPoint(CALayer *layer, NSString *key, CFTimeInterval time) {
    CGPoint p = [[layer valueForKey: key] pointValue];
    if ([[layer animationKeys] count] == 0)
        return p;
    Value model = { .count = 2, .v = { p.x, p.y } };
    Value v = presentedValue(layer, key, KindPoint, model, time);
    return CGPointMake(v.v[0], v.v[1]);
}

CGRect CALayerPresentedRect(CALayer *layer, NSString *key, CFTimeInterval time) {
    CGRect r = [[layer valueForKey: key] rectValue];
    if ([[layer animationKeys] count] == 0)
        return r;
    Value model = { .count = 4, .v = { r.origin.x, r.origin.y, r.size.width, r.size.height } };
    Value v = presentedValue(layer, key, KindRect, model, time);
    return CGRectMake(v.v[0], v.v[1], v.v[2], v.v[3]);
}

CATransform3D CALayerPresentedTransform(CALayer *layer, NSString *key, CFTimeInterval time) {
    CATransform3D t = [key isEqualToString: @"sublayerTransform"] ? [layer sublayerTransform] : [layer transform];
    if ([[layer animationKeys] count] == 0)
        return t;
    Value v = presentedValue(layer, key, KindTransform, transformValue(t), time);
    return transformOfValue(&v);
}

// MARK: - Lifetime

BOOL CAAnimationIsFinishedForRemoval(CAAnimation *animation, CFTimeInterval time) {
    if (![animation isRemovedOnCompletion] || [animation beginTime] <= 0)
        return NO;
    double active = activeDuration(animation);
    double speed = [animation speed];
    if (isinf(active) || speed <= 0)
        return NO;
    return localTime(animation, time, YES) >= active;
}

// Whether a property animation interpolates between different values (one going from
// a value to the same value only holds it).
static BOOL changesValue(CAPropertyAnimation *animation) {
    if ([animation isKindOfClass: [CABasicAnimation class]]) {
        CABasicAnimation *basic = (CABasicAnimation *) animation;
        if ([basic byValue] == nil && [basic fromValue] != nil && [basic toValue] != nil)
            return ![[basic fromValue] isEqual: [basic toValue]];
        return YES;
    }
    if ([animation isKindOfClass: [CAKeyframeAnimation class]]) {
        NSArray *values = [(CAKeyframeAnimation *) animation values];
        for (NSUInteger i = 1; i < [values count]; i++)
            if (![[values objectAtIndex: i] isEqual: [values objectAtIndex: 0]])
                return YES;
        return [(CAKeyframeAnimation *) animation path] != NULL;
    }
    return YES;
}

static BOOL needsFrames(CAAnimation *animation, double parentTime, BOOL topLevel) {
    double local = localTime(animation, parentTime, topLevel);
    if (topLevel && [animation beginTime] <= 0)
        return YES; // not started yet: the next frame starts it
    if ([animation speed] == 0)
        return NO;
    if (local >= activeDuration(animation))
        return NO;
    if ([animation isKindOfClass: [CAAnimationGroup class]]) {
        double time;
        Phase phase;
        // a group that has not begun runs its children from their start later
        if (local < 0)
            return YES;
        if (!simpleTime(animation, parentTime, topLevel, &time, &phase))
            return NO;
        for (CAAnimation *child in [(CAAnimationGroup *) animation animations])
            if (needsFrames(child, time, NO))
                return YES;
        return NO;
    }
    if ([animation isKindOfClass: [CAPropertyAnimation class]] && !changesValue((CAPropertyAnimation *) animation))
        return NO;
    return YES;
}

BOOL CAAnimationNeedsFrames(CAAnimation *animation, CFTimeInterval time) {
    return needsFrames(animation, time, YES);
}
