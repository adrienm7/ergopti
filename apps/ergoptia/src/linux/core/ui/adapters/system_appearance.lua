--- core/ui/adapters/system_appearance.lua

--- ==============================================================================
--- MODULE: System Appearance (Linux)
--- DESCRIPTION:
--- Gives this process's GTK windows the light or dark appearance chosen in the
--- desktop's settings: their title bars, the pages WebKit draws in them and the
--- color shown before a page is drawn. It follows a change while a window is
--- open.
---
--- FEATURES & RATIONALE:
--- 1. GTK 3 does not follow the choice by itself. GNOME, KDE Plasma and the
---    others publish it through the settings portal, while WebKitGTK answers
---    prefers-color-scheme from GTK's own setting: on a dark GNOME every window
---    stayed light.
--- 2. « No preference » gives back the setting GTK started with, so a user who
---    chose a dark GTK theme in settings.ini keeps it.
--- 3. Never waits: the answers land on a private main context, read on the
---    daemon's own turns until the first one, then when a window is about to be
---    built and while one is open. The daemon holds the keyboard, and a portal
---    can take seconds to start.
--- 4. A desktop without the portal keeps GTK's own setting, reported once.
--- ==============================================================================

local M = {}

local Canvas = require("_generated.page_canvas")
local Logger = require("core.logger.engine.shim")

local LOG = "core.ui.adapters.system_appearance"

-- The settings portal (org.freedesktop.portal.Settings, version 1 and later).
local PORTAL_NAME = "org.freedesktop.portal.Desktop"
local PORTAL_PATH = "/org/freedesktop/portal/desktop"
local PORTAL_INTERFACE = "org.freedesktop.portal.Settings"
local SETTING = { "org.freedesktop.appearance", "color-scheme" }
-- The portal's color-scheme values: 0 is « no preference ».
local PREFERS_DARK = 1
local PREFERS_LIGHT = 2
-- What GDBus reads as « your own time limit ».
local GDBUS_OWN_TIME = -1

-- { context, bus, settings, own, answered, loop, timings } once started: `own` is GTK's
-- initial setting, `answered` whether the first question has its answer or its
-- refusal, the last two what ensure_started was given.
local _state = nil




-- ==================================
-- ==================================
-- ======= 1/ Meaning ===============
-- ==================================
-- ==================================

--- Whether the windows are dark for one portal answer.
--- @param value any The portal's color-scheme.
--- @param own boolean The setting GTK started with.
--- @return boolean
function M.is_dark(value, own)
	if value == PREFERS_DARK then return true end
	if value == PREFERS_LIGHT then return false end
	return own
end

--- The number inside a portal answer: Read wraps it in one or two variants and
--- the reply's own tuple, by version.
--- @param variant userdata|table A GLib.Variant.
--- @return number|nil
local function unwrap(variant)
	while variant do
		local kind = variant:get_type_string()
		if kind == "u" then return variant:get_uint32() end
		if kind == "v" then
			variant = variant:get_variant()
		elseif kind == "(v)" then
			variant = variant:get_child_value(0)
		else
			return nil
		end
	end
	return nil
end




-- ==================================
-- ==================================
-- ======= 2/ Following =============
-- ==================================
-- ==================================

--- Applies one portal answer to GTK's setting, which WebKit follows live.
--- @param variant userdata|table A GLib.Variant.
local function apply(variant)
	local value = unwrap(variant)
	if value == nil then
		Logger.warn(LOG, "The settings portal gave an unknown appearance (%s).", variant:get_type_string())
		return
	end
	local dark = M.is_dark(value, _state.own)
	if _state.settings.gtk_application_prefer_dark_theme == dark then return end
	_state.settings.gtk_application_prefer_dark_theme = dark
	Logger.info(LOG, "The windows follow the desktop's %s appearance.", dark and "dark" or "light")
end

--- Watches the portal's changes, then asks for the current value.
--- @param lgi table
--- @param bus userdata|table The session bus.
local function watch(lgi, bus)
	local Gio, GLib = lgi.Gio, lgi.GLib
	_state.bus = bus
	bus:signal_subscribe(PORTAL_NAME, PORTAL_INTERFACE, "SettingChanged", PORTAL_PATH, SETTING[1],
		Gio.DBusSignalFlags.NONE, function(_, _, _, _, _, parameters)
			if parameters:get_child_value(1):get_string() == SETTING[2] then apply(parameters:get_child_value(2)) end
		end)
	bus:call(PORTAL_NAME, PORTAL_PATH, PORTAL_INTERFACE, "Read", GLib.Variant("(ss)", SETTING), nil,
		Gio.DBusCallFlags.NONE, GDBUS_OWN_TIME, nil, function(_, result)
			_state.answered = true
			local reply, err = bus:call_finish(result)
			if reply then
				apply(reply)
			else
				Logger.info(LOG, "The desktop publishes no appearance (%s): the windows keep GTK's own.", tostring(err))
			end
		end)
end

--- Asks for the session bus, whose answers land on the private context.
--- @param lgi table
--- @param loop table See ensure_started.
--- @param timings table See ensure_started.
local function ask(lgi, loop, timings)
	local settings = lgi.Gtk.Settings.get_default()
	assert(settings, "GTK has no settings")
	_state = {
		context = lgi.GLib.MainContext.new(), settings = settings,
		own = settings.gtk_application_prefer_dark_theme == true, answered = false,
		loop = loop, timings = timings,
	}
	_state.context:push_thread_default()
	local asked, refusal = pcall(lgi.Gio.bus_get, lgi.Gio.BusType.SESSION, nil, function(_, result)
		local bus, err = lgi.Gio.bus_get_finish(result)
		if bus then
			watch(lgi, bus)
		else
			_state.answered = true
			Logger.info(LOG, "No session bus (%s): the windows keep GTK's own appearance.", tostring(err))
		end
	end)
	_state.context:pop_thread_default()
	assert(asked, refusal)
end

--- Takes the answers and changes that have arrived, without waiting for any: one
--- may have come while no window was open.
function M.poll()
	if not _state then return end
	_state.context:push_thread_default()
	for _ = 1, _state.timings.count("ui", "system_appearance_events_per_poll") do
		if _state.context:iteration(false) ~= true then break end
	end
	_state.context:pop_thread_default()
end

--- Looks for the first answer on the daemon's turns, until it has arrived.
local function await_first_answer()
	M.poll()
	if _state.answered then return end
	_state.loop.defer(await_first_answer, _state.timings.ms("ui", "system_appearance_poll_ms"))
end

--- Starts following the desktop's appearance unless it is followed already.
--- Returns at once. A refusal leaves the windows in GTK's own appearance: they
--- open all the same.
--- @param lgi table The binding whose GTK has a display.
--- @param loop table The event loop, handed in with the timings: both reach the
---   windows, and requiring them here would close a circle.
--- @param timings table The shared timings reader.
--- @return boolean started False when it already follows, or cannot.
function M.ensure_started(lgi, loop, timings)
	if _state then return false end
	local asked, refusal = pcall(ask, lgi, loop, timings)
	if not asked then
		_state = nil
		Logger.warn(LOG, "The desktop's appearance cannot be followed: %s.", tostring(refusal))
		return false
	end
	loop.defer(await_first_answer)
	return true
end

--- Whether the desktop asks for dark windows now.
--- @return boolean
function M.is_dark_now()
	return _state ~= nil and _state.settings.gtk_application_prefer_dark_theme == true
end

--- The color a window shows until its page is drawn: the page's own canvas.
--- @return string "#rrggbb"
function M.canvas()
	return M.is_dark_now() and Canvas.dark or Canvas.light
end

--- Gives a web view the page's canvas before its page: WebKit's own is white.
--- @param lgi table
--- @param webview userdata|table A WebKit2.WebView without a page.
function M.paint_canvas(lgi, webview)
	local painted, refusal = pcall(function()
		local canvas = lgi.Gdk.RGBA()
		assert(canvas:parse(M.canvas()), "GDK refused the color")
		webview:set_background_color(canvas)
	end)
	if not painted then Logger.warn(LOG, "A window waits in WebKit's own color: %s.", tostring(refusal)) end
end

return M
