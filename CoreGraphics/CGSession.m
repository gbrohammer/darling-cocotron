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

#import <CoreGraphics/CGSession.h>
#include <pwd.h>
#include <unistd.h>

// The key strings as observed on macOS 27.2.1 (most use the CGS prefix of the window server).
const CFStringRef kCGSessionUserIDKey = CFSTR("kCGSSessionUserIDKey");
const CFStringRef kCGSessionUserNameKey = CFSTR("kCGSSessionUserNameKey");
const CFStringRef kCGSessionConsoleSetKey = CFSTR("kCGSSessionConsoleSetKey");
const CFStringRef kCGSessionOnConsoleKey = CFSTR("kCGSSessionOnConsoleKey");
const CFStringRef kCGSessionLoginDoneKey = CFSTR("kCGSessionLoginDoneKey");

// A program in Darling runs in the session of the user who started it, whose desktop it
// draws on: the session is on the console and its login is done.
CFDictionaryRef CGSessionCopyCurrentDictionary(void) {
    uid_t uid = getuid();
    struct passwd *entry = getpwuid(uid);
    CFMutableDictionaryRef session = CFDictionaryCreateMutable(kCFAllocatorDefault, 0,
        &kCFTypeDictionaryKeyCallBacks, &kCFTypeDictionaryValueCallBacks);
    if (session == NULL)
        return NULL;

    int64_t uidValue = uid, consoleSet = 0;
    CFNumberRef number = CFNumberCreate(kCFAllocatorDefault, kCFNumberSInt64Type, &uidValue);
    if (number) {
        CFDictionarySetValue(session, kCGSessionUserIDKey, number);
        CFRelease(number);
    }
    number = CFNumberCreate(kCFAllocatorDefault, kCFNumberSInt64Type, &consoleSet);
    if (number) {
        CFDictionarySetValue(session, kCGSessionConsoleSetKey, number);
        CFRelease(number);
    }
    if (entry != NULL && entry->pw_name != NULL) {
        CFStringRef name = CFStringCreateWithCString(kCFAllocatorDefault, entry->pw_name, kCFStringEncodingUTF8);
        if (name) {
            CFDictionarySetValue(session, kCGSessionUserNameKey, name);
            CFRelease(name);
        }
    }
    CFDictionarySetValue(session, kCGSessionOnConsoleKey, kCFBooleanTrue);
    CFDictionarySetValue(session, kCGSessionLoginDoneKey, kCFBooleanTrue);
    return session;
}
