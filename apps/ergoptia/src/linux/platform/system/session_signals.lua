--- platform/system/session_signals.lua

--- ==============================================================================
--- MODULE: Session Lock and Sleep Signals (Linux)
--- DESCRIPTION:
--- Tells when the session locks or the machine goes to sleep, from the signals
--- logind sends on the system bus. It runs in the focus worker, which already
--- has a GLib main loop, so it costs no process of its own and polls nothing.
---
--- FEATURES & RATIONALE:
--- 1. Three signals: PrepareForSleep before a sleep, a session's Lock, and its
---    LockedHint, which a desktop that locks by itself sets (GNOME, KDE).
--- 2. The session of another user counts too: what follows only forgets.
--- 3. Best effort: without logind the caller is told so.
--- ==============================================================================

local M = {}

local G_BUS_TYPE_SYSTEM = 1
--- The subscriptions: interface, signal, and the interface whose properties changed.
M.SIGNALS = {
	{ "org.freedesktop.login1.Manager", "PrepareForSleep" },
	{ "org.freedesktop.login1.Session", "Lock" },
	{ "org.freedesktop.DBus.Properties", "PropertiesChanged", "org.freedesktop.login1.Session" },
}

--- Whether a signal means that the user leaves the session.
--- @param signal string The signal's name.
--- @param parameters string Its parameters, as GLib prints them.
--- @return boolean
function M.ends_session(signal, parameters)
	if signal == "Lock" then return true end
	if signal == "PrepareForSleep" then return parameters == "(true,)" end
	return parameters:find("'LockedHint': <true>", 1, true) ~= nil
end

--- Subscribes on the current GLib main loop, for as long as the process lives.
--- @param ffi table LuaJIT FFI, with g_error_free declared.
--- @param glib table libglib-2.0.
--- @param on_end function fn(), called when the session locks or sleeps.
--- @return boolean subscribed
function M.watch(ffi, glib, on_end)
	local loaded, gio = pcall(ffi.load, "libgio-2.0.so.0")
	if not loaded then return false end
	-- atspi_focus_watch_worker.lua declares the first of these too: the same
	-- declaration twice is accepted.
	ffi.cdef([[
		void *g_bus_get_sync(int bus_type, void *cancellable, void **error);
		unsigned int g_dbus_connection_signal_subscribe(void *connection, const char *sender,
			const char *iface, const char *member, const char *path, const char *arg0, int flags,
			void (*callback)(void *, const char *, const char *, const char *, const char *, void *, void *),
			void *data, void *destroy);
		char *g_variant_print(void *value, int type_annotate);
		void g_free(void *memory);
		void g_dbus_connection_set_exit_on_close(void *connection, int exit_on_close);
	]])
	local error_slot = ffi.new("void *[1]")
	local connection = gio.g_bus_get_sync(G_BUS_TYPE_SYSTEM, nil, error_slot)
	if error_slot[0] ~= nil then glib.g_error_free(error_slot[0]) end
	if connection == nil then return false end
	-- A system bus that restarts must not end the focus worker with it.
	gio.g_dbus_connection_set_exit_on_close(connection, 0)
	-- Kept for the life of the process: GLib holds the pointer.
	M._callback = ffi.cast("void (*)(void *, const char *, const char *, const char *, const char *, void *, void *)",
		function(_, _, _, _, member, parameters)
			pcall(function()
				local printed = glib.g_variant_print(parameters, 0)
				local text = ffi.string(printed)
				glib.g_free(printed)
				if M.ends_session(ffi.string(member), text) then on_end() end
			end)
		end)
	for _, signal in ipairs(M.SIGNALS) do
		if gio.g_dbus_connection_signal_subscribe(connection, "org.freedesktop.login1", signal[1], signal[2], nil, signal[3], 0,
			M._callback, nil, nil) == 0 then return false end
	end
	return true
end

return M
