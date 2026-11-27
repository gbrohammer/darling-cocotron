/*
 * Copyright (C) 2026 Darling Developers
 *
 * CTFontCopyVariationAxesInternal is undocumented; programs built against the macOS SDK use it
 * (Chromium's Blink font matcher on macOS 13+, third_party/blink/renderer/platform/fonts/mac/
 * font_matcher_mac.mm). That source describes it as the axes CTFontCopyVariationAxes gives, without
 * the localized axis names (WebKit commit 1842365d413e, Apple feedback FB13788219):
 * https://developer.apple.com/documentation/coretext/ctfontcopyvariationaxes(_:)
 *
 * For every installed font, the internal axes must match the public ones key by key except for
 * kCTFontVariationAxisNameKey, which the internal ones never carry; a font without axes gives no axes
 * from either. Prints SKIP for the variable-font part when no installed font has axes.
 *
 * Usage: coretext-variation-axes-internal
 * Prints PASS/FAIL/SKIP lines; exit status 1 on failure.
 */
#include <ApplicationServices/ApplicationServices.h>
#include <stdio.h>

extern CFArrayRef CTFontCopyVariationAxesInternal(CTFontRef font);

static int failures;

static void expect(int ok, const char *what)
{
	printf("%s %s\n", ok ? "PASS" : "FAIL", what);
	if (!ok)
		failures++;
}

static CFIndex countOf(CFArrayRef axes)
{
	return axes != NULL ? CFArrayGetCount(axes) : 0;
}

// Whether internal has the keys of public, with equal values, except for the name.
static int sameExceptName(CFDictionaryRef public, CFDictionaryRef internal)
{
	const CFStringRef keys[] = {
		kCTFontVariationAxisIdentifierKey, kCTFontVariationAxisMinimumValueKey,
		kCTFontVariationAxisMaximumValueKey, kCTFontVariationAxisDefaultValueKey,
		kCTFontVariationAxisHiddenKey,
	};
	for (size_t k = 0; k < sizeof keys / sizeof keys[0]; k++) {
		CFTypeRef a = CFDictionaryGetValue(public, keys[k]);
		CFTypeRef b = CFDictionaryGetValue(internal, keys[k]);
		if ((a == NULL) != (b == NULL) || (a != NULL && !CFEqual(a, b)))
			return 0;
	}
	return 1;
}

int main(void)
{
	CTFontCollectionRef collection = CTFontCollectionCreateFromAvailableFonts(NULL);
	CFArrayRef faces = collection != NULL ? CTFontCollectionCreateMatchingFontDescriptors(collection) : NULL;
	if (faces == NULL || CFArrayGetCount(faces) == 0) {
		printf("SKIP no installed fonts\n");
		return 0;
	}

	CFIndex variable = 0, plainAgree = 0, plain = 0;
	int axesMatch = 1, noNames = 1, sameOrder = 1;
	for (CFIndex i = 0; i < CFArrayGetCount(faces); i++) {
		CTFontRef font = CTFontCreateWithFontDescriptor((CTFontDescriptorRef) CFArrayGetValueAtIndex(faces, i), 14, NULL);
		if (font == NULL)
			continue;
		CFArrayRef public = CTFontCopyVariationAxes(font);
		CFArrayRef internal = CTFontCopyVariationAxesInternal(font);
		if (countOf(public) == 0) {
			plain++;
			if (countOf(internal) == 0)
				plainAgree++;
		} else {
			variable++;
			if (countOf(internal) != countOf(public)) {
				sameOrder = 0;
			} else {
				for (CFIndex a = 0; a < countOf(public); a++) {
					CFDictionaryRef p = CFArrayGetValueAtIndex(public, a);
					CFDictionaryRef n = CFArrayGetValueAtIndex(internal, a);
					if (!sameExceptName(p, n))
						axesMatch = 0;
					if (CFDictionaryContainsKey(n, kCTFontVariationAxisNameKey))
						noNames = 0;
				}
			}
		}
		if (public != NULL)
			CFRelease(public);
		if (internal != NULL)
			CFRelease(internal);
		CFRelease(font);
	}

	expect(plain == plainAgree, "a font without variation axes has none from the internal call either");
	if (variable == 0) {
		printf("SKIP no installed variable font\n");
	} else {
		expect(sameOrder, "variable fonts: the internal call gives as many axes as the public one");
		expect(axesMatch, "variable fonts: identifier, minimum, maximum, default and hidden match the public axes");
		expect(noNames, "variable fonts: the internal axes carry no localized name");
	}
	CFRelease(faces);
	CFRelease(collection);
	return failures != 0;
}
