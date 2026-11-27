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

// The values a layer shows at a given time: its model values with all of its
// animations applied (see CAAnimationEvaluation.m). Private to QuartzCore.

#import <QuartzCore/CALayer.h>
#import <QuartzCore/CATransform3D.h>

// The presented value of a property of the layer at the media time `time`.
CGFloat CALayerPresentedFloat(CALayer *layer, NSString *key, CFTimeInterval time);
CGPoint CALayerPresentedPoint(CALayer *layer, NSString *key, CFTimeInterval time);
CGRect CALayerPresentedRect(CALayer *layer, NSString *key, CFTimeInterval time);
CATransform3D CALayerPresentedTransform(CALayer *layer, NSString *key, CFTimeInterval time);

// Whether a (top-level) animation is over at `time` and has removedOnCompletion
// set, so that the layer drops it.
BOOL CAAnimationIsFinishedForRemoval(CAAnimation *animation, CFTimeInterval time);

// Whether what the animation shows can still change after `time`: it is running,
// or it starts later. An animation that only holds a value (filling, or one that
// animates from a value to the same value) needs no more frames.
BOOL CAAnimationNeedsFrames(CAAnimation *animation, CFTimeInterval time);
