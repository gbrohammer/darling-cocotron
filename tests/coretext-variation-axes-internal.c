/*
 * Copyright (C) 2026 Darling Developers
 *
 * CTFontCopyVariationAxesInternal is undocumented; programs built against the macOS SDK use it
 * (Chromium's Blink font matcher on macOS 13+, third_party/blink/renderer/platform/fonts/mac/
 * font_matcher_mac.mm). That source describes it as the axes CTFontCopyVariationAxes gives, without
 * localizing the axis names (WebKit commit 1842365d413e, Apple feedback FB13788219):
 * https://developer.apple.com/documentation/coretext/ctfontcopyvariationaxes(_:)
 * Observed on macOS 27.2.1 (Skia, the system UI font): the same axes with the same keys as the public
 * call, names included. Darling does not localize axis names, so for every installed font the internal
 * axes must equal the public ones; a font without axes gives no axes from either. Prints SKIP for the
 * variable-font part when no installed font has axes.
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

int main(void)
{
	CTFontCollectionRef collection = CTFontCollectionCreateFromAvailableFonts(NULL);
	CFArrayRef faces = collection != NULL ? CTFontCollectionCreateMatchingFontDescriptors(collection) : NULL;
	if (faces == NULL || CFArrayGetCount(faces) == 0) {
		printf("SKIP no installed fonts\n");
		return 0;
	}

	CFIndex variable = 0, plainAgree = 0, plain = 0;
	int axesMatch = 1, sameCount = 1, named = 1;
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
			if (countOf(internal) != countOf(public))
				sameCount = 0;
			else if (!CFEqual(public, internal))
				axesMatch = 0;
			for (CFIndex a = 0; a < countOf(public); a++) {
				if (!CFDictionaryContainsKey(CFArrayGetValueAtIndex(public, a), kCTFontVariationAxisNameKey))
					named = 0;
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
		expect(sameCount, "variable fonts: the internal call gives as many axes as the public one");
		expect(axesMatch, "variable fonts: the internal axes equal the public ones");
		if (!named)
			printf("NOTE some public axes have no name\n");
	}
	CFRelease(faces);
	CFRelease(collection);
	return failures != 0;
}
