/*
 This file is part of Darling.

 Copyright (C) 2026 Lubos Dolezel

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

// The idle time of the login session, for CGEventSourceSecondsSinceLastEventType(). macOS answers
// for the combined session and HID states from the input of the whole session, so applications
// (and Chromium's idle detection) see the user as active while they work in other applications.
// A process under Darling only sees the input that reaches its own windows, so the time comes from
// the Linux desktop's standard interfaces instead, tried in this order at first use:
//
// 1. ext-idle-notify-v1 on the Wayland session (WAYLAND_DISPLAY), over a connection of its own,
//    whichever display backend the process uses (WaylandSupport/WaylandIdleMonitor.m).
// 2. org.gnome.Mutter.IdleMonitor.GetIdletime on the session bus (GNOME, on X11 or Wayland).
// 3. org.freedesktop.ScreenSaver.GetSessionIdleTime on the session bus (KDE on X11, and other
//    screen savers; KDE answers NotSupported on Wayland, which counts as absent).
//
// The choice is kept for the life of the process. With none of them, or once the chosen one stops
// answering, the caller falls back to the input of its own process (logged once). DARLING_IDLE_DEBUG=1
// logs the source chosen.

#include "CGSessionIdle.h"
#include "WaylandSupport/DarlingSessionBusAddress.h"
#include <darling_dbus.h>
#include <dispatch/dispatch.h>
#include <pthread.h>
#include <stdarg.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <time.h>
#if DARLING_CG_WAYLAND_IDLE
#include "WaylandSupport/WaylandIdleMonitor.h"
#endif

typedef enum {
	kSourceNone,
	kSourceWayland,
	kSourceMutter,
	kSourceScreenSaver,
} IdleSource;

static IdleSource g_source = kSourceNone;
static bool g_debug;

// The D-Bus sources ask at most once per this interval and extrapolate in between.
#define kQueryInterval 1.0
// How long one query may block the caller (the probe at first use may take longer).
#define kQueryTimeoutMs 250
#define kProbeTimeoutMs 1000
// Consecutive failed queries after which a D-Bus source is given up.
#define kMaxFailures 3

static pthread_mutex_t g_busLock = PTHREAD_MUTEX_INITIALIZER;
static const struct darling_dbus* g_dbus;
static DBusConnection* g_bus;
// KDE's GetSessionIdleTime answers in milliseconds, not the seconds of the specification.
static double g_screenSaverUnit = 1.0;
static double g_lastValue;
static uint64_t g_lastAt;
static int g_failures;

static void logLine(const char* format, ...)
{
	va_list args;
	char line[512];

	va_start(args, format);
	vsnprintf(line, sizeof(line), format, args);
	va_end(args);
	fprintf(stderr, "CoreGraphics: session idle time: %s\n", line);
}

static uint64_t nowNs(void)
{
	return clock_gettime_nsec_np(CLOCK_UPTIME_RAW);
}

static bool openSessionBus(const char** why)
{
	char address[DARLING_SESSION_BUS_ADDRESS_MAX_LENGTH];
	const char* env = getenv("DBUS_SESSION_BUS_ADDRESS");
	const char* runtime = getenv("XDG_RUNTIME_DIR");

	g_dbus = darling_dbus_get(0);
	if (g_dbus == NULL)
	{
		*why = "the D-Bus library cannot be loaded";
		return false;
	}

	if (env != NULL && env[0] != '\0')
	{
		if (!DarlingPortalSessionBusAddressAllowed(env))
		{
			*why = "DBUS_SESSION_BUS_ADDRESS is not a plain socket address";
			return false;
		}
		snprintf(address, sizeof(address), "%s", env);
	}
	else if (runtime != NULL && runtime[0] == '/')
	{
		char path[DARLING_SESSION_BUS_ADDRESS_MAX_LENGTH];
		char* escaped;

		snprintf(path, sizeof(path), "%s/bus", runtime);
		escaped = g_dbus->address_escape_value(path);
		if (escaped == NULL)
		{
			*why = "cannot escape the session bus path";
			return false;
		}
		snprintf(address, sizeof(address), "unix:path=%s", escaped);
		g_dbus->free(escaped);
	}
	else
	{
		*why = "no session bus address (DBUS_SESSION_BUS_ADDRESS, XDG_RUNTIME_DIR)";
		return false;
	}

	DBusError error;
	g_dbus->error_init(&error);
	g_bus = g_dbus->connection_open_private(address, &error);
	if (g_bus != NULL && !g_dbus->bus_register(g_bus, &error))
	{
		g_dbus->connection_close(g_bus);
		g_dbus->connection_unref(g_bus);
		g_bus = NULL;
	}
	g_dbus->error_free(&error);
	if (g_bus == NULL)
		*why = "cannot connect to the session bus";
	return g_bus != NULL;
}

// One call of the source's method. Returns false on any error, with its D-Bus name in errorName.
static bool queryBus(IdleSource source, int timeoutMs, double* seconds, char* errorName, size_t size)
{
	DBusMessage* call;
	DBusMessage* reply;
	DBusMessageIter iterator;
	DBusError error;
	bool ok = false;

	if (source == kSourceMutter)
		call = g_dbus->message_new_method_call("org.gnome.Mutter.IdleMonitor", "/org/gnome/Mutter/IdleMonitor/Core",
			"org.gnome.Mutter.IdleMonitor", "GetIdletime");
	else
		call = g_dbus->message_new_method_call("org.freedesktop.ScreenSaver", "/org/freedesktop/ScreenSaver",
			"org.freedesktop.ScreenSaver", "GetSessionIdleTime");
	if (call == NULL)
		return false;

	g_dbus->error_init(&error);
	reply = g_dbus->connection_send_with_reply_and_block(g_bus, call, timeoutMs, &error);
	g_dbus->message_unref(call);

	if (reply != NULL)
	{
		if (g_dbus->message_iter_init(reply, &iterator))
		{
			int type = g_dbus->message_iter_get_arg_type(&iterator);

			if (source == kSourceMutter && type == DBUS_TYPE_UINT64)
			{
				dbus_uint64_t ms = 0;
				g_dbus->message_iter_get_basic(&iterator, &ms);
				*seconds = ms / 1000.0;
				ok = true;
			}
			else if (source == kSourceScreenSaver && type == DBUS_TYPE_UINT32)
			{
				dbus_uint32_t value = 0;
				g_dbus->message_iter_get_basic(&iterator, &value);
				*seconds = value * g_screenSaverUnit;
				ok = true;
			}
		}
		if (!ok)
			snprintf(errorName, size, "an unexpected reply");
		g_dbus->message_unref(reply);
	}
	else
		snprintf(errorName, size, "%s", error.name ? error.name : "no reply");
	g_dbus->error_free(&error);
	return ok;
}

static void chooseSource(void)
{
	const char* debug = getenv("DARLING_IDLE_DEBUG");
	const char* why = NULL;
	char reason[160];

	g_debug = debug != NULL && strcmp(debug, "1") == 0;

#if DARLING_CG_WAYLAND_IDLE
	if (WaylandIdleMonitorStart(reason, sizeof(reason)))
	{
		g_source = kSourceWayland;
		if (g_debug)
			logLine("from the Wayland compositor, %s", reason);
		return;
	}
	if (g_debug)
		logLine("Wayland: %s", reason);
#else
	if (g_debug)
		logLine("Wayland: CoreGraphics was built without ext-idle-notify-v1");
#endif

	if (!openSessionBus(&why))
	{
		if (g_debug)
			logLine("D-Bus: %s", why);
	}
	else
	{
		static const IdleSource busSources[] = { kSourceMutter, kSourceScreenSaver };
		const char* desktop = getenv("XDG_CURRENT_DESKTOP");

		if (desktop != NULL && strstr(desktop, "KDE") != NULL)
			g_screenSaverUnit = 0.001;

		for (size_t i = 0; i < sizeof(busSources) / sizeof(busSources[0]); i++)
		{
			IdleSource source = busSources[i];
			const char* name = source == kSourceMutter ? "org.gnome.Mutter.IdleMonitor.GetIdletime"
				: "org.freedesktop.ScreenSaver.GetSessionIdleTime";
			double seconds;

			if (queryBus(source, kProbeTimeoutMs, &seconds, reason, sizeof(reason)))
			{
				g_source = source;
				g_lastValue = seconds;
				g_lastAt = nowNs();
				if (g_debug)
					logLine("from %s%s (now %.1f s)", name,
						source == kSourceScreenSaver && g_screenSaverUnit != 1.0 ? ", read as milliseconds (KDE)" : "",
						seconds);
				return;
			}
			// NotSupported (KDE on Wayland), ServiceUnknown, UnknownMethod...: not available.
			if (g_debug)
				logLine("%s: %s", name, reason);
		}
		g_dbus->connection_close(g_bus);
		g_dbus->connection_unref(g_bus);
		g_bus = NULL;
	}

	logLine("no session-wide source (ext-idle-notify-v1, org.gnome.Mutter.IdleMonitor, "
		"org.freedesktop.ScreenSaver); only the input of this process counts");
}

static bool busIdleSeconds(double* seconds)
{
	bool ok = true;

	pthread_mutex_lock(&g_busLock);
	if (g_bus == NULL)
		ok = false;
	else
	{
		uint64_t now = nowNs();
		double age = now > g_lastAt ? (now - g_lastAt) / 1e9 : 0;

		if (age >= kQueryInterval)
		{
			double value;
			char reason[160];

			if (queryBus(g_source, kQueryTimeoutMs, &value, reason, sizeof(reason)))
			{
				g_failures = 0;
				g_lastValue = value;
				g_lastAt = now;
				age = 0;
			}
			else if (++g_failures >= kMaxFailures)
			{
				logLine("the session bus source stopped answering (%s); only the input of this process counts from now on",
					reason);
				g_dbus->connection_close(g_bus);
				g_dbus->connection_unref(g_bus);
				g_bus = NULL;
				ok = false;
			}
			else
			{
				// Try again at the next call after the interval, extrapolating meanwhile.
				g_lastValue += age;
				g_lastAt = now;
				age = 0;
			}
		}
		// Nothing newer is known: the idle time has grown since the answer.
		*seconds = g_lastValue + age;
	}
	pthread_mutex_unlock(&g_busLock);
	return ok;
}

bool _CGSessionIdleSeconds(double* seconds)
{
	static dispatch_once_t once;

	dispatch_once(&once, ^{
		chooseSource();
	});

	switch (g_source)
	{
#if DARLING_CG_WAYLAND_IDLE
		case kSourceWayland:
		{
			static bool reportedLoss;

			if (WaylandIdleMonitorSeconds(seconds))
				return true;
			if (!__atomic_exchange_n(&reportedLoss, true, __ATOMIC_RELAXED))
				logLine("lost the Wayland compositor connection; only the input of this process counts from now on");
			return false;
		}
#endif
		case kSourceMutter:
		case kSourceScreenSaver:
			return busIdleSeconds(seconds);
		default:
			return false;
	}
}
