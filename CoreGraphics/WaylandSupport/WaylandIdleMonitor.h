/* The idle time of the Wayland session, from ext-idle-notify-v1.

 Permission is hereby granted, free of charge, to any person obtaining a copy of
 this software and associated documentation files (the "Software"), to deal in
 the Software without restriction, including without limitation the rights to
 use, copy, modify, merge, publish, distribute, sublicense, and/or sell copies
 of the Software, and to permit persons to whom the Software is furnished to do
 so, subject to the following conditions:

 The above copyright notice and this permission notice shall be included in all
 copies or substantial portions of the Software.

 THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR
 IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY,
 FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE
 AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER
 LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM,
 OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN THE
 SOFTWARE. */

#ifndef WAYLAND_IDLE_MONITOR_H
#define WAYLAND_IDLE_MONITOR_H

#include <stdbool.h>
#include <stddef.h>

// Compiled into CoreGraphics itself (not a backend), so that a process drawing through X11 also
// learns the idle time of the Wayland session it runs in. It opens its own connection to the
// compositor, separate from any connection of the Wayland backends, and needs only
// libwayland-client, loaded with dlopen() like the backends load it (the same rules apply: no
// variadic calls and no listener structs across the Darwin/Linux boundary, see WaylandLibrary.h).
//
// The compositor reports when the seat has had no input for a short timeout (idled) and when input
// starts again (resumed); a thread of its own receives those, so the time an idled event arrives
// is when the timeout elapsed and the last input was one timeout earlier.

// Connects and starts watching, once per process. Returns false, with the reason in `why`, when
// there is no compositor, no libwayland-client, no wl_seat or no ext_idle_notifier_v1. Waits at
// most about a second for the compositor; later calls return the first answer at once.
bool WaylandIdleMonitorStart(char *why, size_t size);

// The seconds since the last input on the seat, accurate to the timeout of the notification
// (0 while input is recent). Returns false once the connection is lost; it is not reopened.
bool WaylandIdleMonitorSeconds(double *seconds);

#endif
