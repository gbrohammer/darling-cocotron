/* Copyright (c) 2006-2007 Christopher J. W. Lloyd

Permission is hereby granted, free of charge, to any person obtaining a copy of
this software and associated documentation files (the "Software"), to deal in
the Software without restriction, including without limitation the rights to
use, copy, modify, merge, publish, distribute, sublicense, and/or sell copies of
the Software, and to permit persons to whom the Software is furnished to do so,
subject to the following conditions:

The above copyright notice and this permission notice shall be included in all
copies or substantial portions of the Software.

THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR
IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY, FITNESS
FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE AUTHORS OR
COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER LIABILITY, WHETHER
IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM, OUT OF OR IN
CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN THE SOFTWARE. */

#import <Foundation/NSBundle.h>
#import <AppKit/AppKitIvarLayout.h>

@class NSData, NSURL, NSString;
@protocol NSSoundDelegate;

// Legacy ObjC ABI (i386): instance size must stay 0x28, Apple's; the last reserved word holds the pointer to the
// extras.
@interface NSSound : NSObject <NSCopying> {
    NS_LEGACY_IVAR_PAD(_NSSoundReserved, 32)
    NS_EXTRA_IVARS_BEGIN(NSSound)
        NSData *_data;
        NSURL *_url;
        id _player;           // AVAudioPlayer
        id _playerDelegate;   // forwards the player's end to the sound
        id _delegate;         // not retained
        NSString *_name;
        NSString *_playbackDeviceIdentifier;
        BOOL _loops;
        BOOL _playing;
        BOOL _paused;
    NS_EXTRA_IVARS_END(NSSound)
}

+ (NSArray *) soundUnfilteredFileTypes;

+ (NSSound *) soundNamed: (NSString *) name;

- (id) initWithContentsOfFile: (NSString *) path
                  byReference: (BOOL) byReference;
- (id) initWithContentsOfURL: (NSURL *) url byReference: (BOOL) byReference;
- (id) initWithData: (NSData *) data;
- (BOOL) setName: (NSString *) name;
- (NSString *) name;

- (BOOL) play;
- (BOOL) pause;
- (BOOL) resume;
- (BOOL) stop;
- (BOOL) isPlaying;

@property(assign) id<NSSoundDelegate> delegate;
@property(readonly) NSTimeInterval duration;
@property NSTimeInterval currentTime;
@property float volume;
@property BOOL loops;
@property(copy) NSString *playbackDeviceIdentifier;

@end

@interface NSBundle (NSSound)
- (NSString *) pathForSoundResource: (NSString *) sound;
@end

@protocol NSSoundDelegate <NSObject>
@optional
- (void) sound: (NSSound *) sound didFinishPlaying: (BOOL) finished;
@end
