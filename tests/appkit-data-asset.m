// Copyright (C) 2026 Darling Developers
//
// NSDataAsset reads the data sets of a bundle's compiled asset catalog. Microsoft Teams' notification service loads
// its ringtones with it; the class was a stub, so -name returned nil and the service crashed (strlen of a NULL
// -UTF8String) when a meeting started.
//
// The catalog is tests/fixtures/assetcatalog/Assets-data.car (written by make-data-car.py): data sets chime
// (public.mp3, 40 bytes) and Notes (public.plain-text), and an image Red. The test puts it in a bundle of its own.
// The file is not one macOS reads (see make-data-car.py); the behaviour checked was observed on macOS 27.2.1 with the
// catalog of Teams' notification service, where Darling also returns the same bytes for every data set (md5).
// Checked: the data,
// name and type identifier; nil for a name in another case, an unknown name, an empty name, an image's name and a
// bundle without a catalog; -copy returns the object; -data is the same object each time; the description.
// Usage: appkit-data-asset <path of Assets-data.car>
// Build: clang -framework AppKit appkit-data-asset.m (no ARC)
#import <AppKit/AppKit.h>

static int failures;
#define CHECK(cond, ...) do { if (cond) { printf("PASS: "); } else { printf("FAIL: "); failures++; } printf(__VA_ARGS__); printf("\n"); } while (0)

int main(int argc, char **argv)
{
	setvbuf(stdout, NULL, _IONBF, 0);
	if (argc < 2) {
		printf("usage: %s <Assets-data.car>\n", argv[0]);
		return 2;
	}
	@autoreleasepool {
		NSFileManager *fm = [NSFileManager defaultManager];
		NSString *root = [NSTemporaryDirectory() stringByAppendingPathComponent: [NSString stringWithFormat: @"data-asset-%d", getpid()]];
		NSString *resources = [root stringByAppendingPathComponent: @"Test.bundle/Contents/Resources"];
		[fm createDirectoryAtPath: resources withIntermediateDirectories: YES attributes: nil error: NULL];
		[fm copyItemAtPath: [NSString stringWithUTF8String: argv[1]] toPath: [resources stringByAppendingPathComponent: @"Assets.car"] error: NULL];
		NSBundle *bundle = [NSBundle bundleWithPath: [root stringByAppendingPathComponent: @"Test.bundle"]];

		unsigned char chime[40] = { 'I', 'D', '3' };
		for (int i = 3; i < 40; i++)
			chime[i] = (unsigned char) (i * 7 % 256);
		NSDataAsset *asset = [[NSDataAsset alloc] initWithName: @"chime" bundle: bundle];
		CHECK(asset != nil, "a data set is found by name");
		CHECK([[asset name] isEqualToString: @"chime"], "name (%s)", [[asset name] UTF8String]);
		CHECK([[asset typeIdentifier] isEqualToString: @"public.mp3"], "type identifier (%s)", [[asset typeIdentifier] UTF8String]);
		CHECK([[asset data] isEqualToData: [NSData dataWithBytes: chime length: sizeof chime]], "data (%lu bytes)",
		      (unsigned long) [[asset data] length]);
		CHECK([asset data] == [asset data], "the same data object each time");
		CHECK([asset copy] == asset, "a copy is the object itself");
		NSString *expected = [NSString stringWithFormat: @"<NSDataAsset: %p> name:'chime' typeIdentifier='public.mp3' data=%p (length=40)",
		                                                 asset, [asset data]];
		CHECK([[asset description] isEqualToString: expected], "description (%s)", [[asset description] UTF8String]);

		NSDataAsset *notes = [[NSDataAsset alloc] initWithName: @"Notes" bundle: bundle];
		CHECK([[notes typeIdentifier] isEqualToString: @"public.plain-text"] &&
		      [[notes data] isEqualToData: [@"hello, data set\n" dataUsingEncoding: NSUTF8StringEncoding]],
		      "a second data set (%s)", [[notes typeIdentifier] UTF8String]);

		CHECK([[NSDataAsset alloc] initWithName: @"Chime" bundle: bundle] == nil, "names are case-sensitive");
		CHECK([[NSDataAsset alloc] initWithName: @"nosuch" bundle: bundle] == nil, "an unknown name gives nil");
		CHECK([[NSDataAsset alloc] initWithName: @"" bundle: bundle] == nil, "an empty name gives nil");
		CHECK([[NSDataAsset alloc] initWithName: @"Red" bundle: bundle] == nil, "an image is not a data set");
		CHECK([[NSDataAsset alloc] initWithName: @"chime"] == nil, "the main bundle (no catalog) gives nil");

		[fm removeItemAtPath: root error: NULL];
	}
	if (failures)
		printf("FAILED %d\n", failures);
	else
		printf("ALL PASSED\n");
	return failures != 0;
}
