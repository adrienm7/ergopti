--- tests/support/menu/indicator_world_mut.lua

--- ==============================================================================
--- MODULE: Indicator World (Linux tray tests)
--- DESCRIPTION:
--- Runs the real tray/adapters/appindicator.lua, its own binding included, over
--- recorded GTK, GObject, libayatana and libdbusmenu doubles: the module loads
--- its libraries through a stand-in FFI and every native call lands in one
--- ordered trace (native_trace_mut.lua).
---
--- FEATURES & RATIONALE:
--- 1. The binding is exercised, not injected, so the sonames, the declarations
---    and the display check are part of what a test states.
--- 2. Casts are strict: a value cast to a C type the module never needs raises.
--- 3. Signals are delivered as GTK delivers them, in connection order, blocked
---    handlers skipped.
--- ==============================================================================

local helpers = require("tests.helpers")
local Trace = require("tests.support.menu.native_trace_mut")
local APP = require("core.text._generated.identifiers").product_names.app
local APP_ID = APP:lower()

local M = {}

local GTK_NAMES = [[gtk_menu_new gtk_menu_item_new_with_label gtk_check_menu_item_new_with_label
	gtk_separator_menu_item_new gtk_check_menu_item_set_active gtk_check_menu_item_set_draw_as_radio
	gtk_menu_item_set_submenu gtk_menu_shell_append gtk_menu_shell_insert gtk_widget_set_sensitive gtk_widget_show_all
	gtk_widget_show gtk_init_check gtk_events_pending gtk_main_iteration_do gtk_window_new gtk_window_set_title
	gtk_window_set_position gtk_window_set_default_size gtk_window_present gtk_container_add
	gtk_container_set_border_width gtk_label_new gtk_label_set_text gtk_label_set_line_wrap
	gtk_label_set_max_width_chars gtk_label_set_selectable gtk_widget_hide_on_delete gtk_widget_destroy]]
local GOBJECT_NAMES = [[g_signal_connect_data g_signal_handler_block g_signal_handler_unblock g_object_unref
	g_main_context_default g_main_context_acquire g_main_context_release g_main_context_prepare g_main_context_query
	g_main_context_check]]
local INDICATOR_NAMES = [[app_indicator_new app_indicator_set_status app_indicator_set_menu app_indicator_set_icon_full
	app_indicator_set_title]]

--- What the module asks the loader for, by the library a name stands for.
local LIBRARY_OF = {
	["gtk-3.so.0"] = "gtk", ["gtk-3"] = "gtk",
	["gobject-2.0.so.0"] = "gobject", ["gobject-2.0"] = "gobject",
	["ayatana-appindicator3.so.1"] = "indicator", ["ayatana-appindicator3"] = "indicator",
	["appindicator3.so.1"] = "indicator", ["/opt/run/lib/tray/libayatana-appindicator3.so.1"] = "indicator",
	["dbusmenu-gtk3.so.4"] = "dbusmenu_gtk", ["dbusmenu-gtk3"] = "dbusmenu_gtk",
	["dbusmenu-glib.so.4"] = "dbusmenu_glib", ["dbusmenu-glib"] = "dbusmenu_glib",
}

--- The lines a successful binding records with the system's libraries.
M.BIND_LINES = {
	"cdef", 'load("gtk-3.so.0")', 'load("gobject-2.0.so.0")', 'load("ayatana-appindicator3.so.1")',
	"gtk_init_check(nil, nil)",
	"success [tray.adapters.appindicator] Tray backend bound (libayatana-appindicator, the system's).",
}




-- ==============================================
-- ==============================================
-- ======= 1/ Native doubles ====================
-- ==============================================
-- ==============================================

--- Builds the five libraries of a world.
--- @param world table
--- @param trace table
--- @return table libraries
local function libraries(world, trace)
	local function make(kind) return function() return trace.handle(kind) end end
	--- Finds a widget's connection by its id.
	local function connection(widget, id)
		for _, entry in ipairs(widget.signals) do if entry.id == id then return entry end end
		error("no signal " .. tostring(id) .. " on " .. widget.name)
	end
	local signals = 0
	return {
		gtk = Trace.library(trace, GTK_NAMES, {
			gtk_menu_new = make("menu"),
			gtk_menu_item_new_with_label = make("item"),
			gtk_check_menu_item_new_with_label = make("check"),
			gtk_separator_menu_item_new = make("separator"),
			gtk_check_menu_item_set_active = function() if world.refuse_active then error("GTK refused the mark", 0) end end,
			gtk_init_check = function() return world.no_display and 0 or 1 end,
			gtk_events_pending = function()
				if world.pending == 0 then return 0 end
				world.pending = (world.pending or 0) - 1
				return 1
			end,
			gtk_window_new = function() return not world.refuse_window and trace.handle("window") or nil end,
			gtk_label_new = make("label"),
		}),
		gobject = Trace.library(trace, GOBJECT_NAMES, {
			g_signal_connect_data = function(widget, signal, callback, data)
				signals = signals + 1
				widget.signals[#widget.signals + 1] = { id = 100 + signals, signal = signal, callback = callback, data = data }
				return 100 + signals
			end,
			g_signal_handler_block = function(widget, id) connection(widget, id).blocked = true end,
			g_signal_handler_unblock = function(widget, id) connection(widget, id).blocked = false end,
			g_main_context_default = function() return { name = "context" } end,
			g_main_context_acquire = function() return world.context_busy and 0 or 1 end,
			g_main_context_prepare = function(_, priority)
				if world.refuse_prepare then error("GLib refused to prepare", 0) end
				priority[0] = 5
			end,
			g_main_context_query = function(_, _, timeout)
				timeout[0] = world.timeout_ms or -1
				return world.descriptors or 0
			end,
		}),
		indicator = Trace.library(trace, INDICATOR_NAMES, {
			app_indicator_new = function() return not world.refuse_indicator and trace.handle("indicator") or nil end,
			app_indicator_set_status = function() return world.status_answer and world.status_answer() end,
		}),
		dbusmenu_gtk = Trace.library(trace, "dbusmenu_gtk_parse_get_cached_item", {
			dbusmenu_gtk_parse_get_cached_item = function(widget)
				return not world.unexported and { name = "exported:" .. widget.name } or nil
			end,
		}),
		dbusmenu_glib = Trace.library(trace,
			"dbusmenu_menuitem_property_set_byte_array dbusmenu_menuitem_property_remove", {}),
	}
end

--- The FFI stand-in.
--- @param world table
--- @param trace table
--- @return table ffi
local function foreign(world, trace)
	local natives = libraries(world, trace)
	local handlers = 0
	trace.cdefs = {}
	return {
		cdef = function(text)
			trace.cdefs[#trace.cdefs + 1] = text
			trace.say("cdef")
			local refusal = (world.cdef_errors or {})[#trace.cdefs]
			if refusal then error(refusal, 0) end
		end,
		load = function(name)
			trace.call("load", name)
			local library = assert(LIBRARY_OF[name], "unexpected library " .. tostring(name))
			if (world.absent or {})[library] or (world.refused or {})[name] then error("cannot open " .. name, 0) end
			return natives[library]
		end,
		new = function(kind, count)
			trace.call("new", kind, count)
			return { name = kind .. (count and " x" .. count or ""), [0] = 0 }
		end,
		cast = function(kind, value)
			if kind == "ErgoptiActivateHandler" then
				handlers = handlers + 1
				return { name = "handler", run = value, slot = handlers }
			elseif kind == "GCallback" and value == natives.gtk.gtk_widget_hide_on_delete then
				return { name = "hide-on-delete" }
			elseif kind == "GCallback" then
				return { name = "dispatcher:" .. value.slot, run = value.run }
			elseif kind == "gpointer" then
				return { name = "id:" .. value, address = value }
			elseif kind == "intptr_t" then
				return value.address
			end
			error("unexpected cast to " .. tostring(kind))
		end,
	}
end




-- ==============================================
-- ==============================================
-- ======= 2/ Running a case ====================
-- ==============================================
-- ==============================================

--- Delivers one signal to every unblocked handler, in connection order.
--- @param widget table
--- @param signal string
function M.emit(widget, signal)
	local entries = {}
	for index, entry in ipairs(widget.signals) do entries[index] = entry end
	for _, entry in ipairs(entries) do
		if entry.signal == signal and not entry.blocked then entry.callback.run(widget, entry.data) end
	end
end

--- Runs a body over a fresh indicator module in a described world.
--- @param world table|nil { absent?, refused?, cdef_errors?, no_display?, prefix?, managers?, no_shell?, no_jit?, ... };
---   the body may change what the natives answer.
--- @param body function Receives the module, the trace and the world.
--- @return any The body's results.
function M.run(world, body)
	world = world or {}
	local trace = Trace.new()
	local shell = { has_command = function(name) return (world.managers or {})[name] == true end }
	world.interpreted = {}
	local compiler = { off = function(fn) world.interpreted[#world.interpreted + 1] = fn end }
	return Trace.with(package.loaded, {
		ffi = foreign(world, trace),
		["core.logger.engine.shim"] = Trace.logger(trace),
		["core.logger.engine.perf_counters"] = Trace.perf(trace),
		["core.timing.engine.timings"] = Trace.timings({ ["adapters.idle_wait_ms"] = 11 }),
		["core.process.adapters.shell_runner"] = shell,
		["settings.engine.preferences.owned_programs"] = { prefix = function() return world.prefix end },
	}, function()
		return Trace.without_new_globals(function()
			local indicator = Trace.with(_G, { jit = not world.no_jit and compiler or false }, function()
				return helpers.fresh_module("tray.adapters.appindicator")
			end)
			return body(indicator, trace, world)
		end)
	end)
end

--- Runs a body over an icon already created, the trace emptied.
--- @param world table|nil
--- @param body function Receives the module, the trace and the world.
--- @return any The body's results.
function M.live(world, body)
	return M.run(world, function(indicator, trace, given)
		assert(indicator.create(APP_ID, "logo", "", "") == true, "the icon was not created")
		trace.take()
		return body(indicator, trace, given)
	end)
end

return M
