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

#ifndef CGSESSION_H
#define CGSESSION_H

#import <CoreFoundation/CoreFoundation.h>

CF_EXTERN_C_BEGIN

// Keys of the dictionary CGSessionCopyCurrentDictionary returns.
extern const CFStringRef kCGSessionUserIDKey; // CFNumber, the user id
extern const CFStringRef kCGSessionUserNameKey; // CFString, the short user name
extern const CFStringRef kCGSessionConsoleSetKey; // CFNumber
extern const CFStringRef kCGSessionOnConsoleKey; // CFBoolean
extern const CFStringRef kCGSessionLoginDoneKey; // CFBoolean

// The current user session, or NULL when the caller is not in one.
extern CFDictionaryRef CGSessionCopyCurrentDictionary(void);

CF_EXTERN_C_END

#endif /* CGSESSION_H */
