--- platform/focus/atspi_switch.lua

--- ==============================================================================
--- MODULE: Session Accessibility Switch (Linux)
--- DESCRIPTION:
--- Turns the desktop session's accessibility switch on for the focus worker
--- (atspi_focus_watch_worker.lua), and back off once the watch
--- (atspi_focus_watch.lua) of the worker that turned it on has stopped.
--- ==============================================================================

local M = {}

local G_BUS_TYPE_SESSION = 2
local A11Y_BUS, A11Y_PATH, A11Y_STATUS = "org.a11y.Bus", "/org/a11y/bus", "org.a11y.Status"

-- The command that turns the session's accessibility switch back off. The
-- worker turns it on when it finds it off ("enabled_now"); every application
-- then publishes its accessibility tree for the rest of the session, which
-- costs memory and CPU for nothing once Ergopti has stopped.
local A11Y_RESTORE_ARGS = { "call", "--session", "--timeout", "2", "--dest", "org.a11y.Bus",
	"--object-path", "/org/a11y/bus", "--method", "org.freedesktop.DBus.Properties.Set",
	"org.a11y.Status", "IsEnabled", "<false>" }

--- Turns the session's accessibility switch on when it is off, the supported
--- way an on-screen keyboard or a screen reader does: org.a11y.Status IsEnabled
--- on the session bus. Qt, Chromium and Firefox put their windows on the
--- accessibility bus only while it is on, and a window that is not there has no
--- field the password check could read (decided 2026-11-25, see TODO.md).
--- @param ffi table LuaJIT FFI, with the worker's GLib declarations loaded.
--- @param glib table libglib-2.0.
--- @param gobject table libgobject-2.0.
--- @param timeout_ms number Bound of each bus call.
--- @return string status "enabled", "enabled_now" or "unavailable".
function M.turn_on(ffi, glib, gobject, timeout_ms)
	local loaded, gio = pcall(ffi.load, "libgio-2.0.so.0")
	if not loaded then return "unavailable" end
	ffi.cdef([[
		void *g_bus_get_sync(int bus_type, void *cancellable, void **error);
		void *g_dbus_connection_call_sync(void *connection, const char *bus_name, const char *path,
			const char *iface, const char *method, void *parameters, void *reply_type, int flags,
			int timeout_ms, void *cancellable, void **error);
		void *g_variant_new_string(const char *value);
		void *g_variant_new_boolean(int value);
		void *g_variant_new_variant(void *value);
		void *g_variant_new_tuple(void **children, size_t count);
		void *g_variant_get_child_value(void *value, size_t index);
		void *g_variant_get_variant(void *value);
		int g_variant_get_boolean(void *value);
		const char *g_variant_get_type_string(void *value);
		void g_variant_unref(void *value);
	]])
	local error_slot = ffi.new("void *[1]")
	local connection = gio.g_bus_get_sync(G_BUS_TYPE_SESSION, nil, error_slot)
	if error_slot[0] ~= nil then glib.g_error_free(error_slot[0]) end
	if connection == nil then return "unavailable" end
	local function call(method, children)
		local slot = ffi.new("void *[1]")
		local arguments = ffi.new("void *[?]", #children)
		for index, child in ipairs(children) do arguments[index - 1] = child end
		local reply = gio.g_dbus_connection_call_sync(connection, A11Y_BUS, A11Y_PATH,
			"org.freedesktop.DBus.Properties", method, glib.g_variant_new_tuple(arguments, #children),
			nil, 0, timeout_ms, nil, slot)
		if slot[0] ~= nil then glib.g_error_free(slot[0]) end
		return reply
	end
	local status = "unavailable"
	local reply = call("Get", { glib.g_variant_new_string(A11Y_STATUS), glib.g_variant_new_string("IsEnabled") })
	if reply ~= nil then
		local enabled = nil
		if ffi.string(glib.g_variant_get_type_string(reply)) == "(v)" then
			local boxed = glib.g_variant_get_child_value(reply, 0)
			local value = glib.g_variant_get_variant(boxed)
			if ffi.string(glib.g_variant_get_type_string(value)) == "b" then enabled = glib.g_variant_get_boolean(value) ~= 0 end
			glib.g_variant_unref(value)
			glib.g_variant_unref(boxed)
		end
		glib.g_variant_unref(reply)
		if enabled == true then
			status = "enabled"
		elseif enabled == false then
			local set = call("Set", { glib.g_variant_new_string(A11Y_STATUS), glib.g_variant_new_string("IsEnabled"),
				glib.g_variant_new_variant(glib.g_variant_new_boolean(1)) })
			if set ~= nil then glib.g_variant_unref(set); status = "enabled_now" end
		end
	end
	gobject.g_object_unref(connection)
	return status
end

--- Turns the session's accessibility switch back off through gdbus.
--- @return boolean restored
--- @return string|nil reason Why it could not be restored.
function M.restore()
	local ShellRunner = require("core.process.adapters.shell_runner")
	if not ShellRunner.has_command("gdbus", true) then return false, "gdbus is not installed" end
	local words = { require("core.process.engine.system_commands").path("gdbus") }
	for _, argument in ipairs(A11Y_RESTORE_ARGS) do words[#words + 1] = ShellRunner.quote(argument) end
	if ShellRunner.run(table.concat(words, " ") .. " >/dev/null 2>&1") ~= true then
		return false, "the accessibility bus refused the change"
	end
	return true
end

return M
