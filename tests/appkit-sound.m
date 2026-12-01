// Copyright (C) 2026 Darling Developers
//
// NSSound plays sound data: Microsoft Teams' notification service makes its ringtone players with -initWithData: (mp3
// data of its asset catalog), sets loops, a delegate and a playback device, and plays and stops them. -initWithData:
// was missing (an unrecognized selector) and -play, -stop raised.
//
// The sound is a 0.4 s WAV (16-bit mono 22050 Hz, a quiet 440 Hz tone) made in memory. Checked, as on macOS 27.2.1
// (notes/macos-observations/nssound.md): data that is not audio and empty data give nil; the duration; -play returns
// YES and then NO while playing; -pause keeps -isPlaying YES and -resume returns YES; -stop returns YES, calls the
// delegate with NO before it returns and ends -isPlaying; -resume after -stop returns NO; playing to the end calls
// the delegate with YES; a looping sound still plays after its duration; a copy is a new sound that does not play and
// does not loop. Plays on the default output (quietly). Prints PASS/FAIL lines.
#import <AppKit/AppKit.h>
#include <math.h>

static int failures;
#define CHECK(cond, ...) do { if (cond) { printf("PASS: "); } else { printf("FAIL: "); failures++; } printf(__VA_ARGS__); printf("\n"); } while (0)

@interface Delegate : NSObject <NSSoundDelegate> {
@public
	int calls;
	BOOL lastFinished;
}
@end

@implementation Delegate
- (void) sound: (NSSound *) sound didFinishPlaying: (BOOL) finished
{
	calls++;
	lastFinished = finished;
}
@end

static void spin(double seconds)
{
	[[NSRunLoop currentRunLoop] runUntilDate: [NSDate dateWithTimeIntervalSinceNow: seconds]];
}

static void put32(NSMutableData *d, uint32_t v) { [d appendBytes: &v length: 4]; }
static void put16(NSMutableData *d, uint16_t v) { [d appendBytes: &v length: 2]; }

static NSData *tone(void)
{
	const uint32_t rate = 22050, frames = rate * 4 / 10;
	NSMutableData *d = [NSMutableData data];
	[d appendBytes: "RIFF" length: 4]; put32(d, 36 + frames * 2); [d appendBytes: "WAVEfmt " length: 8];
	put32(d, 16); put16(d, 1); put16(d, 1); put32(d, rate); put32(d, rate * 2); put16(d, 2); put16(d, 16);
	[d appendBytes: "data" length: 4]; put32(d, frames * 2);
	for (uint32_t i = 0; i < frames; i++)
		put16(d, (uint16_t) (int16_t) (1500 * sin(2 * M_PI * 440 * i / rate)));
	return d;
}

int main(void)
{
	setvbuf(stdout, NULL, _IONBF, 0);
	@autoreleasepool {
		[NSApplication sharedApplication];
		CHECK([[NSSound alloc] initWithData: [@"not audio" dataUsingEncoding: NSUTF8StringEncoding]] == nil, "data that is not audio gives nil");
		CHECK([[NSSound alloc] initWithData: [NSData data]] == nil, "empty data gives nil");

		NSSound *sound = [[NSSound alloc] initWithData: tone()];
		Delegate *delegate = [[Delegate alloc] init];
		[sound setDelegate: delegate];
		CHECK(sound != nil && fabs([sound duration] - 0.4) < 0.02, "a WAV in memory (duration %.3f)", [sound duration]);
		CHECK(![sound isPlaying] && ![sound loops] && [sound name] == nil, "not playing, not looping, no name");

		CHECK([sound play] && [sound isPlaying], "-play starts it");
		CHECK(![sound play], "-play returns NO while it plays");
		CHECK([sound pause] && [sound isPlaying], "-pause returns YES and -isPlaying stays YES");
		CHECK([sound resume] && [sound isPlaying], "-resume returns YES");
		BOOL stopped = [sound stop];
		CHECK(stopped && delegate->calls == 1 && !delegate->lastFinished && ![sound isPlaying],
		      "-stop calls the delegate with NO before it returns (calls %d)", delegate->calls);
		CHECK([sound stop] && delegate->calls == 1, "-stop again returns YES and does not call the delegate");
		CHECK(![sound resume], "-resume after -stop returns NO");

		CHECK([sound play], "-play again");
		spin([sound duration] + 1.0);
		CHECK(delegate->calls == 2 && delegate->lastFinished && ![sound isPlaying], "the end calls the delegate with YES (calls %d)",
		      delegate->calls);

		[sound setLoops: YES];
		CHECK([sound play], "-play a looping sound");
		spin([sound duration] + 0.4);
		CHECK([sound isPlaying] && delegate->calls == 2, "a looping sound plays past its duration");
		[sound stop];
		CHECK(delegate->calls == 3 && !delegate->lastFinished, "-stop ends the loop");

		NSSound *copy = [sound copy];
		CHECK(copy != nil && copy != sound && ![copy isPlaying] && ![copy loops], "a copy is a new sound that does not loop");
	}
	if (failures)
		printf("FAILED %d\n", failures);
	else
		printf("ALL PASSED\n");
	return failures != 0;
}
