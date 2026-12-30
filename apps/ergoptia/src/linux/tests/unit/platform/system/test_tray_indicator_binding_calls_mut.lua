--- tests/unit/platform/system/test_tray_indicator_binding_calls_mut.lua

--- ==============================================================================
--- MODULE: Tray indicator: its libraries, its idle wait and its C declarations
--- DESCRIPTION:
--- test_tray_indicator.lua injects the binding, so nothing ran the code that
--- makes it. These cases load the libraries through a stand-in FFI and state
--- which sonames are tried, what is said when one is missing, how GLib's main
--- context joins the daemon's idle wait, and what each C prototype declares.
--- ==============================================================================

local helpers = require("tests.helpers")
local Trace = require("tests.support.menu.native_trace_mut")
local World = require("tests.support.menu.indicator_world_mut")

local TAG = "[tray.adapters.appindicator] "

--- Compares two traces line by line.
--- @param actual table
--- @param expected table
local function assert_trace(actual, expected)
	helpers.assert_eq(Trace.difference(actual, expected), "none")
end

--- The binding's answer and trace in one world.
--- @param world table
--- @return boolean available, table lines, string|nil missing
local function bind_in(world)
	return World.run(world, function(indicator, trace)
		local available = indicator.is_available()
		local lines = trace.take()
		local missing = indicator.missing_component()
		helpers.assert_eq(indicator.is_available(), available)
		assert_trace(trace.take(), {})
		return available, lines, missing
	end)
end




-- ==============================================
-- ==============================================
-- ======= 1/ Loading the libraries =============
-- ==============================================
-- ==============================================

local GENERIC = "install the libayatana-appindicator3 package for your distribution"

helpers.describe("tray indicator binding: the libraries", function()
	helpers.it("(indicator-binding) binds the system's libraries once", function()
		local available, lines, missing = bind_in({})
		helpers.assert_eq(available, true)
		helpers.assert_nil(missing)
		assert_trace(lines, World.BIND_LINES)
	end)

	helpers.it("(indicator-binding) names the components as the start check shows them", function()
		World.run(nil, function(indicator)
			helpers.assert_eq(indicator.GTK_COMPONENT, "GTK 3")
			helpers.assert_eq(indicator.INDICATOR_COMPONENT, "libayatana-appindicator3")
			helpers.assert_eq(indicator.BUNDLED_INDICATOR, "lib/tray/libayatana-appindicator3.so.1")
		end)
	end)

	helpers.it("(indicator-binding) tries the recipient's libayatana before the bundled copy", function()
		World.run(nil, function(indicator)
			local system = { "ayatana-appindicator3.so.1", "ayatana-appindicator3", "appindicator3.so.1" }
			helpers.assert_eq(indicator.indicator_candidates(nil), system)
			system[4] = "/opt/run/lib/tray/libayatana-appindicator3.so.1"
			helpers.assert_eq(indicator.indicator_candidates("/opt/run"), system)
		end)
		local available, lines = bind_in({ prefix = "/opt/run", refused = { ["ayatana-appindicator3.so.1"] = true,
			["ayatana-appindicator3"] = true, ["appindicator3.so.1"] = true } })
		helpers.assert_eq(available, true)
		assert_trace(lines, { "cdef", 'load("gtk-3.so.0")', 'load("gobject-2.0.so.0")',
			'load("ayatana-appindicator3.so.1")', 'load("ayatana-appindicator3")', 'load("appindicator3.so.1")',
			'load("/opt/run/lib/tray/libayatana-appindicator3.so.1")', "gtk_init_check(nil, nil)",
			"success " .. TAG .. "Tray backend bound (libayatana-appindicator, the bundled fallback)." })
	end)

	helpers.it("(indicator-binding) falls back to the unversioned GTK and GObject names", function()
		local available, lines = bind_in({ refused = { ["gtk-3.so.0"] = true, ["gobject-2.0.so.0"] = true } })
		helpers.assert_eq(available, true)
		assert_trace({ lines[2], lines[3], lines[4], lines[5], lines[6] }, { 'load("gtk-3.so.0")', 'load("gtk-3")',
			'load("gobject-2.0.so.0")', 'load("gobject-2.0")', 'load("ayatana-appindicator3.so.1")' })
	end)

	helpers.it("(indicator-binding) names the missing component, libayatana first", function()
		for _, case in ipairs({
			{ absent = { gtk = true }, component = "GTK 3" },
			{ absent = { gobject = true }, component = "GTK 3" },
			{ absent = { indicator = true }, component = "libayatana-appindicator3" },
			{ absent = { gtk = true, indicator = true }, component = "libayatana-appindicator3" },
		}) do
			local available, lines, missing = bind_in({ absent = case.absent })
			helpers.assert_eq(available, false)
			helpers.assert_eq(missing, case.component)
			helpers.assert_eq(lines[#lines],
				"error " .. TAG .. "Tray unavailable — " .. case.component .. " is missing. Try: " .. GENERIC)
		end
	end)

	helpers.it("(indicator-binding) asked first, the missing component probes the libraries itself", function()
		World.run({ absent = { gtk = true } }, function(indicator)
			helpers.assert_eq(indicator.missing_component(), "GTK 3")
		end)
	end)

	helpers.it("(indicator-binding) gives the install command of the machine's package manager", function()
		local function hint_with(managers, no_shell)
			local world = { absent = { indicator = true }, managers = managers }
			local lines
			World.run(world, function(indicator, trace)
				local function probe() indicator.is_available() lines = trace.take() end
				if no_shell then Trace.without_module("core.process.adapters.shell_runner", probe) else probe() end
			end)
			return (lines[#lines]:gsub("^.*Try: ", ""))
		end
		helpers.assert_eq(hint_with({ ["apt-get"] = true }), "sudo apt-get install libayatana-appindicator3-1")
		helpers.assert_eq(hint_with({ dnf = true }), "sudo dnf install libayatana-appindicator-gtk3")
		helpers.assert_eq(hint_with({ pacman = true }), "sudo pacman -S libayatana-appindicator")
		helpers.assert_eq(hint_with({ zypper = true }), "sudo zypper install libayatana-appindicator3-1")
		helpers.assert_eq(hint_with({ apk = true }), "sudo apk add libayatana-appindicator")
		helpers.assert_eq(hint_with({ apk = true, dnf = true }), "sudo dnf install libayatana-appindicator-gtk3")
		helpers.assert_eq(hint_with({ dnf = true }, true), GENERIC, "without the shell runner nothing can be probed")
	end)
end)

helpers.describe("tray indicator binding: the libraries", function()
	helpers.it("(indicator-binding) a session without a display has no tray and no missing package", function()
		local available, lines, missing = bind_in({ no_display = true })
		helpers.assert_eq(available, false)
		helpers.assert_nil(missing)
		helpers.assert_eq(lines[#lines], "error " .. TAG .. "GTK could not connect to a display — no tray on this session.")
	end)

	helpers.it("(indicator-binding) an interpreter without an FFI has no tray", function()
		local function refused(prepare)
			World.run(nil, function(indicator, trace)
				prepare(function()
					helpers.assert_eq(indicator.is_available(), false)
					helpers.assert_eq(indicator.is_available(), false)
				end)
				assert_trace(trace.lines, { "error " .. TAG .. "No LuaJIT FFI — the tray needs it." })
			end)
		end
		refused(function(body) Trace.without_module("ffi", body) end)
		refused(function(body) Trace.with(package.loaded, { ffi = "stub" }, body) end)
	end)

	helpers.it("(indicator-binding) refused declarations stop the binding, repeated ones do not", function()
		local available, lines = bind_in({ cdef_errors = { "syntax error" } })
		helpers.assert_eq(available, false)
		assert_trace(lines, { "cdef", "error " .. TAG .. "ffi.cdef failed: syntax error" })
		helpers.assert_eq((bind_in({ cdef_errors = { "redefinition of 'GtkWidget'" } })), true)
	end)

	helpers.it("(indicator-binding) the test seam swaps the binding and gives the previous one back", function()
		World.run(nil, function(indicator)
			local other = { name = "other" }
			helpers.assert_nil(indicator._set_binding_for_test(other))
			helpers.assert_true(indicator._set_binding_for_test(false) == other)
			helpers.assert_eq(indicator.is_available(), false)
			helpers.assert_eq(indicator._set_binding_for_test(nil), false)
			helpers.assert_eq(indicator.is_available(), true)
		end)
	end)
end)




-- ==============================================
-- ==============================================
-- ======= 2/ The event loop ====================
-- ==============================================
-- ==============================================

--- Opens a wait and gives everything it answered.
--- @param companion table
--- @return table answers { count = values answered, fds, descriptors, limit }
local function begin(companion)
	local function pack(...) return { count = select("#", ...), fds = (...), descriptors = (select(2, ...)),
		limit = (select(3, ...)) } end
	return pack(companion.begin())
end

helpers.describe("tray indicator binding: the event loop", function()
	helpers.it("(indicator-binding) drains at most 32 events a tick, or the budget given", function()
		World.live({ pending = 100 }, function(indicator, trace, world)
			helpers.assert_eq(indicator.pump(), 32)
			helpers.assert_eq(world.pending, 68)
			trace.take()
			helpers.assert_eq(indicator.pump(1), 1)
			assert_trace(trace.take(), { "gtk_events_pending()", "gtk_main_iteration_do(0)" })
			world.pending = 1
			helpers.assert_eq(indicator.pump(), 1)
			assert_trace(trace.take(), { "gtk_events_pending()", "gtk_main_iteration_do(0)", "gtk_events_pending()" })
		end)
		World.run({ no_display = true }, function(indicator) helpers.assert_eq(indicator.pump(), 0) end)
	end)

	helpers.it("(indicator-binding) keeps every frame GTK may call back through out of the JIT", function()
		World.run(nil, function(indicator, _, world)
			local companion = indicator.wait_companion()
			helpers.assert_eq(#world.interpreted, 3)
			helpers.assert_true(world.interpreted[1] == indicator.pump)
			helpers.assert_true(world.interpreted[2] == companion.begin)
			helpers.assert_true(world.interpreted[3] == companion.finish)
			helpers.assert_true(indicator.wait_companion() == companion, "one companion for the process")
		end)
		World.run({ no_jit = true }, function(indicator) helpers.assert_eq(indicator.is_available(), true) end)
	end)

	helpers.it("(indicator-binding) floors GLib's next timer to the short wait", function()
		World.run(nil, function(indicator)
			helpers.assert_eq({ indicator.glib_limit_ms(0), indicator.glib_limit_ms(11), indicator.glib_limit_ms(12),
				indicator.glib_limit_ms(-1) }, { 11, 11, 12, -1 })
		end)
	end)

	helpers.it("(indicator-binding) lends GLib's descriptors to one wait, then hands them back", function()
		World.live({ descriptors = 3, timeout_ms = 40 }, function(indicator, trace, world)
			local companion = indicator.wait_companion()
			companion.finish()
			assert_trace(trace.take(), {})
			local first = begin(companion)
			helpers.assert_eq({ first.fds.name, first.descriptors, first.limit }, { "ErgoptiGPollFD[?] x6", 3, 40 })
			assert_trace(trace.take(), {
				"cdef", "g_main_context_default()", 'new("int[1]", nil)', 'new("int[1]", nil)',
				"g_main_context_acquire(context)", "g_main_context_prepare(context, int[1])",
				"g_main_context_query(context, 5, int[1], nil, 0)",
				'new("ErgoptiGPollFD[?]", 6)',
				"g_main_context_query(context, 5, int[1], ErgoptiGPollFD[?] x6, 6)",
			})
			companion.finish()
			assert_trace(trace.take(), { "g_main_context_check(context, 5, ErgoptiGPollFD[?] x6, 3)",
				"g_main_context_release(context)" })
			companion.finish()
			assert_trace(trace.take(), {})
			world.descriptors, world.timeout_ms = 6, -1
			local second = begin(companion)
			helpers.assert_eq({ second.fds.name, second.descriptors, second.limit }, { "ErgoptiGPollFD[?] x6", 6, -1 })
			assert_trace(trace.take(), {
				"g_main_context_acquire(context)", "g_main_context_prepare(context, int[1])",
				"g_main_context_query(context, 5, int[1], ErgoptiGPollFD[?] x6, 6)",
			})
			companion.finish()
			helpers.assert_eq(trace.take()[1], "g_main_context_check(context, 5, ErgoptiGPollFD[?] x6, 6)")
			world.descriptors, world.timeout_ms = 7, 0
			local third = begin(companion)
			helpers.assert_eq({ third.fds.name, third.descriptors, third.limit }, { "ErgoptiGPollFD[?] x14", 7, 11 })
		end)
	end)
end)

helpers.describe("tray indicator binding: the event loop", function()
	helpers.it("(indicator-binding) a context owned elsewhere is left alone this tick", function()
		World.live({ context_busy = true, descriptors = 3 }, function(indicator, trace, world)
			local companion = indicator.wait_companion()
			local busy = begin(companion)
			helpers.assert_eq({ busy.count, busy.fds, busy.descriptors }, { 2, nil, 0 })
			helpers.assert_eq(trace.take()[5], "g_main_context_acquire(context)")
			companion.finish()
			assert_trace(trace.take(), {})
			world.context_busy = false
			helpers.assert_eq(begin(companion).descriptors, 3)
		end)
	end)

	helpers.it("(indicator-binding) a wait that broke off hands back no descriptor", function()
		World.live({ refuse_prepare = true, descriptors = 3 }, function(indicator, trace)
			local companion = indicator.wait_companion()
			helpers.assert_eq(pcall(companion.begin), false)
			trace.take()
			companion.finish()
			local lines = trace.take()
			helpers.assert_eq(#lines, 2)
			helpers.assert_true(lines[1]:find("^g_main_context_check%(.*, 0%)$") ~= nil, lines[1])
			helpers.assert_eq(lines[2], "g_main_context_release(context)")
		end)
	end)

	helpers.it("(indicator-binding) no icon, no wait", function()
		for _, world in ipairs({ {}, { no_display = true } }) do
			World.run(world, function(indicator, trace)
				indicator.is_available()
				trace.take()
				local answers = begin(indicator.wait_companion())
				helpers.assert_eq({ answers.count, answers.fds, answers.descriptors }, { 2, nil, 0 })
				assert_trace(trace.take(), {})
			end)
		end
	end)

	helpers.it("(indicator-binding) refused wait declarations are said once and leave the timed wait", function()
		World.live({ cdef_errors = { [2] = "syntax error" } }, function(indicator, trace)
			local companion = indicator.wait_companion()
			helpers.assert_eq(begin(companion).descriptors, 0)
			assert_trace(trace.take(), { "cdef", "error " .. TAG
				.. "GLib wait bindings refused: syntax error; tray requests wait for the idle tick." })
			helpers.assert_eq(begin(companion).descriptors, 0)
			assert_trace(trace.take(), {})
		end)
		World.live({ cdef_errors = { [2] = "redefinition of 'ErgoptiGPollFD'" }, descriptors = 2 }, function(indicator)
			helpers.assert_eq(begin(indicator.wait_companion()).descriptors, 2)
		end)
	end)
end)




-- ==============================================
-- ==============================================
-- ======= 3/ The C declarations ================
-- ==============================================
-- ==============================================

-- Read back with the real FFI, against prototypes written from GTK 3, GObject,
-- GLib, libayatana-appindicator and libdbusmenu: a wrong width or arity corrupts
-- a call without an error. LuaJIT lane only, the interpreter that has an FFI.
local ok_ffi, ffi = pcall(require, "ffi")
if ok_ffi and ffi.typeinfo then
	helpers.describe("tray indicator binding: the C declarations", function()

		--- Everything the module declares: its three texts, in the order it does,
		--- the later ones using the type names of the first.
		--- @return string text
		local function declared_text()
			return World.live({ descriptors = 1 }, function(indicator, trace)
				indicator.wait_companion().begin()
				local path = "/images/missing.png"
				Trace.with(io, { open = Trace.opener(trace, { [path] = "absent" }) }, function()
					indicator.set_menu({ { title = "Row", image = path } })
				end)
				helpers.assert_eq(#trace.cdefs, 3)
				return table.concat(trace.cdefs)
			end)
		end

		helpers.it("(indicator-binding) declares every C function as the library headers do", function()
			local record = "struct{fd:int32@0 events:uint16@4 revents:uint16@6}"
			helpers.assert_eq(Trace.declare(ffi, declared_text()), {
				GtkWidget = "void", AppIndicator = "void", gpointer = "void*", gboolean = "int32", gulong = "uint64",
				GCallback = "void()*", ErgoptiActivateHandler = "void(void*, void*)*",
				gtk_menu_new = "void*()",
				gtk_menu_item_new_with_label = "void*(const int8*)",
				gtk_check_menu_item_new_with_label = "void*(const int8*)",
				gtk_separator_menu_item_new = "void*()",
				gtk_check_menu_item_set_active = "void(void*, int32)",
				gtk_check_menu_item_set_draw_as_radio = "void(void*, int32)",
				gtk_menu_item_set_submenu = "void(void*, void*)",
				gtk_menu_shell_append = "void(void*, void*)",
				gtk_menu_shell_insert = "void(void*, void*, int32)",
				gtk_widget_set_sensitive = "void(void*, int32)",
				gtk_widget_show_all = "void(void*)",
				gtk_widget_show = "void(void*)",
				gtk_init_check = "int32(int32*, int8***)",
				gtk_events_pending = "int32()",
				gtk_main_iteration_do = "int32(int32)",
				gtk_window_new = "void*(int32)",
				gtk_window_set_title = "void(void*, const int8*)",
				gtk_window_set_position = "void(void*, int32)",
				gtk_window_set_default_size = "void(void*, int32, int32)",
				gtk_window_present = "void(void*)",
				gtk_container_add = "void(void*, void*)",
				gtk_container_set_border_width = "void(void*, uint32)",
				gtk_label_new = "void*(const int8*)",
				gtk_label_set_text = "void(void*, const int8*)",
				gtk_label_set_line_wrap = "void(void*, int32)",
				gtk_label_set_max_width_chars = "void(void*, int32)",
				gtk_label_set_selectable = "void(void*, int32)",
				gtk_widget_hide_on_delete = "int32(void*)",
				gtk_widget_destroy = "void(void*)",
				g_signal_connect_data = "uint64(void*, const int8*, void()*, void*, void*, int32)",
				g_signal_handler_block = "void(void*, uint64)",
				g_signal_handler_unblock = "void(void*, uint64)",
				g_object_unref = "void(void*)",
				app_indicator_new = "void*(const int8*, const int8*, int32)",
				app_indicator_set_status = "void(void*, int32)",
				app_indicator_set_menu = "void(void*, void*)",
				app_indicator_set_icon_full = "void(void*, const int8*, const int8*)",
				app_indicator_set_title = "void(void*, const int8*)",
				ErgoptiGPollFD = record,
				g_main_context_default = "void*()",
				g_main_context_acquire = "int32(void*)",
				g_main_context_release = "void(void*)",
				g_main_context_prepare = "int32(void*, int32*)",
				g_main_context_query = "int32(void*, int32, int32*, " .. record .. "*, int32)",
				g_main_context_check = "int32(void*, int32, " .. record .. "*, int32)",
				DbusmenuMenuitem = "void",
				dbusmenu_gtk_parse_get_cached_item = "void*(void*)",
				dbusmenu_menuitem_property_set_byte_array = "int32(void*, const int8*, const uint8*, uint64)",
				dbusmenu_menuitem_property_remove = "void(void*, const int8*)",
			})
		end)

	end)
end
