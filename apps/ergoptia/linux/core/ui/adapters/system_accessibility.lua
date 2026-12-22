--- core/ui/adapters/system_accessibility.lua

--- ==============================================================================
--- MODULE: System Accessibility Settings (Linux)
--- DESCRIPTION:
--- Reads the desktop's accessibility settings the GNOME schemas expose, which
--- most GTK desktops honour: whether a screen reader is enabled, high contrast,
--- animations and the text scale.
---
--- FEATURES & RATIONALE:
--- 1. In process, never through gsettings: GIO answers from dconf's mapped file
---    in hundredths of a millisecond, while starting one gsettings child held
---    the keyboard for 4 to 6 ms, four times every few seconds. The surfaces
---    that need these settings have GTK bound already, so GIO is loaded.
--- 2. Off the draw: a preview is drawn on a keystroke, so the values come from
---    a cache refreshed on a later turn of the loop, at most every few seconds;
---    the first answer is « all off » until the first refresh lands. Without
---    GIO, or on a desktop without the schemas, a setting reads as off,
---    reported once: GIO aborts the process on an unknown schema or key, so
---    both are looked up first.
--- 3. The screen-reader setting gates the previews' announcement (decided
---    2026-11-17, no setting of its own): with it on, the preview window is an
---    AT-SPI notification Orca speaks when it appears; off, it stays a tooltip.
---    The other drawn windows (the WPM widget, the spotlight overlay) are
---    named for AT-SPI through name_window under the same setting.
--- 4. The text scale (« Large text », org.gnome.desktop.interface
---    text-scaling-factor) is what GTK applies to its own widgets, the dialogs
---    included; a cairo-drawn preview sets its font sizes itself, so it reads
---    the factor here and multiplies them, as Windows does with « Make text
---    bigger ».
--- ==============================================================================

local M = {}

local EventLoop   = require("core.events.loop")
local Logger      = require("core.logger.engine.shim")
local Timings     = require("core.timing.engine.timings")

local LOG = "core.ui.adapters.system_accessibility"

-- How long an answer stays fresh.
local REFRESH_SECONDS = Timings.sec("tooltip", "accessibility_settings_refresh_ms")

--- The settings read, each { schema, key, field, on = the value meaning true },
--- or { schema, key, field, scale = true } for the text scale.
M.KEYS = {
	{ schema = "org.gnome.desktop.a11y.applications", key = "screen-reader-enabled", field = "screen_reader", on = true },
	{ schema = "org.gnome.desktop.a11y.interface", key = "high-contrast", field = "high_contrast", on = true },
	{ schema = "org.gnome.desktop.interface", key = "enable-animations", field = "reduce_motion", on = false },
	{ schema = "org.gnome.desktop.interface", key = "text-scaling-factor", field = "text_scale", scale = true },
}

-- The range the text-scaling-factor schema accepts (an OS fact).
local TEXT_SCALE_MIN, TEXT_SCALE_MAX = 0.5, 3.0

local _settings = { screen_reader = false, high_contrast = false, reduce_motion = false, text_scale = 1 }
local _refreshed_at = nil
-- Whether a refresh is queued.
local _refreshing = false
local _refusal_reported = false
local _started = false
-- The reader (schema, key) -> value|nil: GIO's, or a test's. Nil until the start,
-- false when GIO cannot be bound.
local _read = nil
local _bind_override = nil




-- ==================================
-- ==================================
-- ======= 1/ Reading ===============
-- ==================================
-- ==================================

--- Binds GIO's settings reader.
--- @return function|nil read (schema, key) -> the value, or nil when the desktop
---   has no such setting.
--- @return string|nil refusal
local function bind_gio()
	local bound, source_or_error, Gio = pcall(function()
		local gio = require("lgi").require("Gio")
		return gio.SettingsSchemaSource.get_default(), gio
	end)
	if not bound then return nil, tostring(source_or_error) end
	if not source_or_error then return nil, "no GSettings schema is installed" end
	local opened = {}
	return function(schema_id, key)
		local entry = opened[schema_id]
		if not entry then
			local schema = source_or_error:lookup(schema_id, true)
			if not schema then return nil end
			entry = { schema = schema, settings = Gio.Settings.new_full(schema, nil, nil) }
			opened[schema_id] = entry
		end
		if not entry.schema:has_key(key) then return nil end
		return entry.settings:get_value(key).value
	end
end

--- What one setting means here, or nil when the desktop's value is no answer.
--- @param entry table One of M.KEYS.
--- @param value any What the reader returned.
--- @return boolean|number|nil
function M.interpret(entry, value)
	if entry.scale then
		if type(value) ~= "number" or not (value >= TEXT_SCALE_MIN and value <= TEXT_SCALE_MAX) then return nil end
		return value
	end
	if type(value) ~= "boolean" then return nil end
	return value == entry.on
end

--- Reports a refused read once.
--- @param why string
local function report_refusal(why)
	if _refusal_reported then return end
	_refusal_reported = true
	Logger.info(LOG, "A desktop accessibility setting is unread (%s) — it reads as off.", tostring(why))
end

--- Reads every setting; one that gives no answer keeps its previous value.
local function read_all()
	_refreshing = false
	for _, entry in ipairs(M.KEYS) do
		local ok, value = pcall(_read, entry.schema, entry.key)
		if ok then value = M.interpret(entry, value) else value = nil end
		if value == nil then
			report_refusal(entry.schema .. " " .. entry.key)
		elseif _settings[entry.field] ~= value then
			_settings[entry.field] = value
			Logger.debug(LOG, "Desktop setting %s is now %s.", entry.field, tostring(value))
		end
	end
end

--- Refreshes every setting on a later turn of the loop, never inside the draw
--- that found the cache stale.
local function refresh()
	if _refreshing then return end
	_refreshing = EventLoop.defer(read_all)
end

--- Starts reading the desktop's settings. Before it, and in a process that
--- never calls it (a test), every setting reads as off and GIO is not
--- bound. The drawn surfaces go through ensure_started.
--- @param now number|nil Test seam, see settings.
--- @return boolean started False when already started.
function M.start(now)
	if _started then
		Logger.warn(LOG, "Desktop accessibility settings already read — second start ignored.")
		return false
	end
	_started = true
	local refusal
	_read, refusal = (_bind_override or bind_gio)()
	if not _read then
		_read = false
		report_refusal(refusal)
		return true
	end
	Logger.debug(LOG, "Desktop accessibility settings: read in process.")
	M.settings(now)
	return true
end

--- Starts the reading unless it already runs: the preview, the WPM widget and
--- the spotlight overlay each call it once they have bound GTK, and the first
--- of them starts it.
--- @param now number|nil Test seam, see settings.
--- @return boolean started True when this call started it.
function M.ensure_started(now)
	if _started then return false end
	return M.start(now)
end

--- The desktop's accessibility settings, from the cache; a stale cache starts
--- a background refresh and is answered meanwhile.
--- @param now number|nil Current time in seconds (test seam), os.time() by default.
--- @return table { screen_reader, high_contrast, reduce_motion } booleans and
---   text_scale, the text-scaling-factor (1 until read).
function M.settings(now)
	now = now or os.time()
	if not _started or not _read then return _settings end
	if _refreshed_at == nil or now - _refreshed_at >= REFRESH_SECONDS then
		_refreshed_at = now
		refresh()
	end
	return _settings
end




-- ==================================
-- ==================================
-- ======= 2/ Naming ================
-- ==================================
-- ==================================

--- Gives a drawn window an AT-SPI role and name: a cairo surface has no text
--- a screen reader can read. Orca speaks a NOTIFICATION when it is mapped and
--- reads a named window when the user reaches it.
--- @param window userdata|table The GTK window.
--- @param atk table|nil The Atk namespace; nil leaves the window unnamed.
--- @param role string|nil An Atk.Role member, such as "NOTIFICATION"; nil keeps the window's.
--- @param name string
--- @return boolean named
function M.name_window(window, atk, role, name)
	if type(atk) ~= "table" and type(atk) ~= "userdata" then return false end
	local ok, err = pcall(function()
		local accessible = window:get_accessible()
		if role then accessible:set_role(atk.Role[role]) end
		accessible:set_name(name)
	end)
	if not ok then
		Logger.debug(LOG, "A drawn window could not be named for AT-SPI: %s.", tostring(err))
		return false
	end
	return true
end

--- Test seam: binds this reader instead of GIO's.
--- @param bind function|nil Returns read (schema, key) -> value|nil, or nil and why.
function M._set_binding_for_test(bind)
	_bind_override = bind
end

return M
