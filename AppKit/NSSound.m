/* Copyright (c) 2006-2008 Christopher J. W. Lloyd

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

#import <AppKit/NSRaise.h>
#import <AppKit/NSSound.h>
#import <Foundation/NSArray.h>
#import <Foundation/NSEnumerator.h>
#import <Foundation/NSMutableDictionary.h>
#import <Foundation/NSNumber.h>
#import <Foundation/NSPathUtilities.h>
#import <Foundation/NSString.h>
#import <Foundation/NSData.h>
#import <Foundation/NSURL.h>
#import <Foundation/NSLock.h>
#include <dispatch/dispatch.h>
#include <dlfcn.h>

static NSMutableDictionary *sSounds = nil;

// AVAudioPlayer's initializers (AVFAudio is loaded at run time, its headers are not AppKit's)
@interface NSObject (NSSoundAudioPlayer)
- (id) initWithData: (NSData *) data error: (NSError **) error;
- (id) initWithContentsOfURL: (NSURL *) url error: (NSError **) error;
- (void) setNumberOfLoops: (NSInteger) loops;
@end

@interface NSSoundPlayerDelegate : NSObject {
@public
    NSSound *_sound; // not retained: the sound owns this object
}
@end

@interface NSSound (NSSoundPlayback)
- (void) _playerDidFinish: (BOOL) successfully;
@end

@implementation NSSoundPlayerDelegate
- (void) audioPlayerDidFinishPlaying: (id) player successfully: (BOOL) flag {
    [_sound _playerDidFinish: flag];
}
@end

static Class audioPlayerClass(void) {
    static Class cls = Nil;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        cls = NSClassFromString(@"AVAudioPlayer");
        if (cls == Nil) {
            dlopen("/System/Library/Frameworks/AVFAudio.framework/AVFAudio", RTLD_LAZY | RTLD_GLOBAL);
            cls = NSClassFromString(@"AVAudioPlayer");
        }
        if (cls == Nil)
            NSLog(@"NSSound: AVFAudio's AVAudioPlayer is not available; sounds will not play");
    });
    return cls;
}

@implementation NSSound

+ (NSArray *) soundUnfilteredFileTypes {
    // _soundUnfilteredFileTypes is implemented in a category in the platform
    if ([self respondsToSelector: @selector(_soundUnfilteredFileTypes)])
        return [self performSelector: @selector(_soundUnfilteredFileTypes)];

    return nil;
}

+ (NSSound *) soundNamed: (NSString *) name {

    if (sSounds == nil) {
        sSounds = [[NSMutableDictionary dictionaryWithCapacity: 10] retain];
    }

    NSSound *sound = [sSounds objectForKey: name];
    if (sound == nil) {
        @synchronized(sSounds) {
            // Look for the sound in the bundle
            // FIXME: We really have to search in other places too, like the
            // docs say

            NSArray *types = [NSSound soundUnfilteredFileTypes];
            NSString *type;
            NSEnumerator *enumerator = [types objectEnumerator];
            while ((sound == nil) && (type = [enumerator nextObject])) {
                if ([[NSBundle mainBundle] pathForResource: name
                                                    ofType: type]) {
                    sound = [[[NSSound alloc]
                            initWithContentsOfFile:
                                    [[NSBundle mainBundle]
                                            pathForResource: name
                                                     ofType: type]
                                       byReference: NO] autorelease];
                    // Store it for quick access if asked again
                    [sSounds setObject: sound forKey: name];
                }
            }
        }
    }
    return sound;
}
// Playback: AVFAudio's AVAudioPlayer (AudioFile/ExtAudioFile decoding, AudioQueue output), loaded at run time so
// that AppKit does not link AVFoundation's frameworks. Behaviour as on macOS 27.2.1 (black-box runs with the mp3 data
// sets of Microsoft Teams' notification service, notes/macos-observations/nssound.md):
//  - data that is not audio, and empty data, give nil;
//  - -play returns NO while the sound plays (also while paused); a sound that has played starts again from the start;
//  - -pause and -resume return YES while the sound plays (also repeated); -isPlaying stays YES while paused;
//    -resume returns NO when the sound does not play;
//  - -stop returns YES (also when the sound does not play); stopping a sound that plays calls the delegate's
//    sound:didFinishPlaying: with NO before it returns; the end of the sound calls it with YES;
//  - loops play until -stop;
//  - a copy is a new sound of the same data that does not play and does not loop.
// Not followed: macOS's -play returns NO for a playbackDeviceIdentifier that names no device; Darling's AVAudioPlayer
// has no device choice, so the identifier is kept and the default output plays (logged once).
// Microsoft Teams' notification service plays its ringtones this way. Test: tests/appkit-sound.m

- (id) _initWithData: (NSData *) data url: (NSURL *) url {
    self = [super init];
    if (self == nil)
        return nil;
    Class cls = audioPlayerClass();
    id player = nil;
    if (cls != Nil && data != nil && [data length] > 0)
        player = [(id) [cls alloc] initWithData: data error: NULL];
    else if (cls != Nil && url != nil)
        player = [[cls alloc] initWithContentsOfURL: url error: NULL];
    if (player == nil) {
        [self release];
        return nil;
    }
    NSSoundPlayerDelegate *forwarder = [[NSSoundPlayerDelegate alloc] init];
    forwarder->_sound = self;
    [player setDelegate: forwarder];
    NS_EXTRA(NSSound, self)->_player = player;
    NS_EXTRA(NSSound, self)->_playerDelegate = forwarder;
    NS_EXTRA(NSSound, self)->_data = [data copy];
    NS_EXTRA(NSSound, self)->_url = [url copy];
    return self;
}

- (id) initWithData: (NSData *) data {
    return [self _initWithData: data url: nil];
}

- (id) initWithContentsOfURL: (NSURL *) url byReference: (BOOL) byReference {
    if (url == nil) {
        [self release];
        return nil;
    }
    return [self _initWithData: nil url: url];
}

- (id) initWithContentsOfFile: (NSString *) path
                  byReference: (BOOL) byReference
{
    return [self initWithContentsOfURL: path ? [NSURL fileURLWithPath: path] : nil byReference: byReference];
}

- (void) dealloc {
    if (NS_EXTRA_ALLOCATED(NSSound, self)) {
        id player = NS_EXTRA(NSSound, self)->_player;
        [player setDelegate: nil];
        [player stop];
        [player release];
        NSSoundPlayerDelegate *forwarder = NS_EXTRA(NSSound, self)->_playerDelegate;
        if (forwarder != nil)
            forwarder->_sound = nil;
        [NS_EXTRA(NSSound, self)->_playerDelegate release];
        [NS_EXTRA(NSSound, self)->_data release];
        [NS_EXTRA(NSSound, self)->_url release];
        NSString *name = NS_EXTRA(NSSound, self)->_name;
        if (name != nil && sSounds != nil && [sSounds objectForKey: name] == self)
            [sSounds removeObjectForKey: name];
        [name release];
        [NS_EXTRA(NSSound, self)->_playbackDeviceIdentifier release];
        NS_EXTRA_FREE(NSSound, self);
    }
    [super dealloc];
}

- (id) copyWithZone: (NSZone *) zone {
    return [[NSSound allocWithZone: zone] _initWithData: NS_EXTRA(NSSound, self)->_data url: NS_EXTRA(NSSound, self)->_url];
}

// A name registers the sound for +soundNamed: (as long as no other sound has it).
- (BOOL) setName: (NSString *) name {
    @synchronized([NSSound class]) {
        if (sSounds == nil)
            sSounds = [[NSMutableDictionary dictionaryWithCapacity: 10] retain];
        if (name != nil && [sSounds objectForKey: name] != nil && [sSounds objectForKey: name] != self)
            return NO;
        NSString *old = NS_EXTRA(NSSound, self)->_name;
        if (old != nil && [sSounds objectForKey: old] == self)
            [sSounds removeObjectForKey: old];
        NS_EXTRA(NSSound, self)->_name = [name copy];
        [old release];
        if (name != nil)
            [sSounds setObject: self forKey: name];
        return YES;
    }
}

- (NSString *) name {
    return NS_EXTRA(NSSound, self)->_name;
}

- (id<NSSoundDelegate>) delegate {
    return NS_EXTRA(NSSound, self)->_delegate;
}

- (void) setDelegate: (id<NSSoundDelegate>) delegate {
    NS_EXTRA(NSSound, self)->_delegate = delegate;
}

- (NSTimeInterval) duration {
    return [NS_EXTRA(NSSound, self)->_player duration];
}

- (NSTimeInterval) currentTime {
    return [NS_EXTRA(NSSound, self)->_player currentTime];
}

- (void) setCurrentTime: (NSTimeInterval) time {
    [NS_EXTRA(NSSound, self)->_player setCurrentTime: time];
}

- (float) volume {
    return [NS_EXTRA(NSSound, self)->_player volume];
}

- (void) setVolume: (float) volume {
    [NS_EXTRA(NSSound, self)->_player setVolume: volume];
}

- (BOOL) loops {
    return NS_EXTRA(NSSound, self)->_loops;
}

- (void) setLoops: (BOOL) loops {
    NS_EXTRA(NSSound, self)->_loops = loops;
    [NS_EXTRA(NSSound, self)->_player setNumberOfLoops: loops ? -1 : 0];
}

- (NSString *) playbackDeviceIdentifier {
    return NS_EXTRA(NSSound, self)->_playbackDeviceIdentifier;
}

- (void) setPlaybackDeviceIdentifier: (NSString *) identifier {
    NSString *old = NS_EXTRA(NSSound, self)->_playbackDeviceIdentifier;
    NS_EXTRA(NSSound, self)->_playbackDeviceIdentifier = [identifier copy];
    [old release];
    static BOOL logged;
    if (identifier != nil && !logged) {
        logged = YES;
        NSLog(@"NSSound: playbackDeviceIdentifier %@ is kept, but sounds play on the default output", identifier);
    }
}

- (BOOL) isPlaying {
    return NS_EXTRA(NSSound, self)->_playing;
}

- (BOOL) play {
    if (NS_EXTRA(NSSound, self)->_playing)
        return NO;
    id player = NS_EXTRA(NSSound, self)->_player;
    [player setNumberOfLoops: NS_EXTRA(NSSound, self)->_loops ? -1 : 0];
    [player setCurrentTime: 0];
    if (![player play])
        return NO;
    NS_EXTRA(NSSound, self)->_playing = YES;
    NS_EXTRA(NSSound, self)->_paused = NO;
    return YES;
}

- (BOOL) pause {
    if (!NS_EXTRA(NSSound, self)->_playing)
        return NO;
    if (!NS_EXTRA(NSSound, self)->_paused)
        [NS_EXTRA(NSSound, self)->_player pause];
    NS_EXTRA(NSSound, self)->_paused = YES;
    return YES;
}

- (BOOL) resume {
    if (!NS_EXTRA(NSSound, self)->_playing)
        return NO;
    if (NS_EXTRA(NSSound, self)->_paused && ![NS_EXTRA(NSSound, self)->_player play])
        return NO;
    NS_EXTRA(NSSound, self)->_paused = NO;
    return YES;
}

- (BOOL) stop {
    if (!NS_EXTRA(NSSound, self)->_playing)
        return YES;
    [NS_EXTRA(NSSound, self)->_player stop];
    [NS_EXTRA(NSSound, self)->_player setCurrentTime: 0];
    [self _playerDidFinish: NO];
    return YES;
}

- (void) _playerDidFinish: (BOOL) successfully {
    if (!NS_EXTRA(NSSound, self)->_playing)
        return;
    NS_EXTRA(NSSound, self)->_playing = NO;
    NS_EXTRA(NSSound, self)->_paused = NO;
    id delegate = NS_EXTRA(NSSound, self)->_delegate;
    [[self retain] autorelease];
    if ([delegate respondsToSelector: @selector(sound:didFinishPlaying:)])
        [delegate sound: self didFinishPlaying: successfully];
}

@end

@implementation NSBundle (NSSound)

- (NSString *) pathForSoundResource: (NSString *) name {
    NSArray *types = [NSSound soundUnfilteredFileTypes];
    int i, count = [types count];

    for (i = 0; i < count; i++) {
        NSString *type = [types objectAtIndex: i];
        NSString *path = [self pathForResource: name ofType: type];

        if (path != nil)
            return path;
    }

    return nil;
}

@end
