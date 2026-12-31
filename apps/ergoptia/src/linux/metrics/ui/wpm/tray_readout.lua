--- metrics/ui/wpm/tray_readout.lua

--- ==============================================================================
--- MODULE: WPM Tray Readout (Linux)
--- DESCRIPTION:
--- The live typing speed in the panel, beside the Ergoptia icon: the Linux
--- counterpart of the macOS menu bar readout. A second tray item that appears
--- while the user types, shows the number on the source's color, and leaves
--- the panel when typing stops.
---
--- FEATURES & RATIONALE:
--- 1. An icon, not a label. A StatusNotifier label is drawn by some panels and
---    ignored by others (KDE among them); an icon is drawn by all of them, so
---    the number is painted into the icon itself.
--- 2. Everything it decides is shared: the label, the color, when to show —
---    _shared/metrics/engine/wpm_widget_model.lua, the same code the macOS menu bar
---    readout runs, from the same canon.
--- 3. Two icon files, alternated. Panels cache an icon by its path, so writing
---    a new number to the same file does not always redraw it; a new path does.
--- ==============================================================================

local M = {}
local TableUtil = require("core.text.engine.table_util")

local Logger    = require("core.logger.engine.shim")
local Constants = require("metrics.engine.wpm.constants")
local Timings   = require("core.timing.engine.timings")
local Manifest  = require("menu.engine.manifest_reader")
local Preferences = require("metrics.engine.preferences")
local ConfigPaths = require("settings.engine.paths")
local Shell     = require("core.process.adapters.shell_runner")
local Model     = require("metrics.engine.wpm_widget_model")
local Widget    = require("metrics.ui.wpm.widget")
local ConfigKeys = require("settings.engine.keys")
local SystemCommands = require("core.process.engine.system_commands")

local LOG = "metrics.ui.wpm.tray_readout"

local PREF_PATHS = {
	visible = ConfigKeys.KEY.METRICS_WPM_MENUBAR_VISIBLE,
	colors = ConfigKeys.KEY.METRICS_WPM_MENUBAR_COLORS,
}


local ITEM_ID = "ergoptia-wpm"
local UPDATE_S = Timings.sec("ui", "wpm_menubar_update_ms")

-- The icon's side in pixels: twice a 22 px panel slot, so it stays sharp on a
-- HiDPI panel and is scaled down cleanly on a standard one. The number's size,
-- inset and the fill's radius are fractions of it, from the canon's [menubar].
local ICON_PX = 44

local function shipped(path)
	local value = Manifest.default_for(path)
	if type(value) ~= "boolean" then error("no boolean manifest default for " .. path) end
	return value
end

local DEFAULTS = {
	visible = shipped(ConfigKeys.KEY.METRICS_WPM_MENUBAR_VISIBLE),
	colors = shipped(ConfigKeys.KEY.METRICS_WPM_MENUBAR_COLORS),
}

local _state = {
	running = false,
	use_colors = DEFAULTS.colors,
	handle = nil,
	last_update_s = nil,
	last_key = nil,
	flip = false,
	presentation = nil,
	pending = nil,
}

-- The tray backend and the icon painter; replaceable by tests.
local _tray = nil
local _painter = nil
local _restore_debt = nil
local ensure_item

local clone = TableUtil.deep_copy




-- =========================================
-- =========================================
-- ======= 1/ Choices ======================
-- =========================================
-- =========================================

--- Persists one canonical sparse boolean.
--- @param key string Readout preference name.
--- @param value boolean Desired value.
--- @return boolean committed
local function store_bool(key, value)
	return Preferences.set(assert(PREF_PATHS[key]), value)
end

local function tray()
	if _tray then return _tray end
	local ok, Indicator = pcall(require, "tray.adapters.appindicator")
	if not ok or type(Indicator) ~= "table" then return nil end
	_tray = Indicator
	return _tray
end




-- =========================================
-- =========================================
-- ======= 2/ The icon =====================
-- =========================================
-- =========================================

--- Paints the readout into a PNG: the number on a rounded fill.
--- @param frame table From Model.menubar_frame().
--- @param path string
--- @return boolean
local function paint_png(frame, path)
	local ok_lgi, lgi = pcall(require, "lgi")
	if not ok_lgi then return false end
	local canon = Constants.load()
	if not canon then return false end
	local geometry = Model.icon_geometry(canon, ICON_PX)
	local cairo = lgi.cairo
	local Pango = lgi.require("Pango")
	local PangoCairo = lgi.require("PangoCairo")
	local surface = cairo.ImageSurface.create("ARGB32", ICON_PX, ICON_PX)
	local cr = cairo.Context.create(surface)
	local fill = frame.background or frame.neutral_background
	local alpha = frame.background and frame.background_alpha or 1
	local rgb = Model.rgb(fill)
	local pi = math.pi
	local r = geometry.radius_px
	cr:new_sub_path()
	cr:arc(ICON_PX - r, r, r, -pi / 2, 0)
	cr:arc(ICON_PX - r, ICON_PX - r, r, 0, pi / 2)
	cr:arc(r, ICON_PX - r, r, pi / 2, pi)
	cr:arc(r, r, r, pi, 3 * pi / 2)
	cr:close_path()
	cr:set_source_rgba(rgb.red, rgb.green, rgb.blue, alpha)
	cr:fill()
	local layout = PangoCairo.create_layout(cr)
	-- Grayscale edges: a panel scales and composites the icon, where subpixel
	-- antialiasing shows as color fringes.
	local options = cairo.FontOptions.create()
	options:set_antialias("GRAY")
	PangoCairo.context_set_font_options(layout:get_context(), options)
	layout:context_changed()
	local description = Pango.FontDescription.from_string("Sans Bold")
	description:set_absolute_size(geometry.font_px * Pango.SCALE)
	layout:set_font_description(description)
	-- A character's ink box at the font size, in pixels.
	local function ink_of(char)
		layout:set_text(char, -1)
		local ink = layout:get_extents()
		local box = { x = ink.x / Pango.SCALE, y = ink.y / Pango.SCALE,
			w = ink.width / Pango.SCALE, h = ink.height / Pango.SCALE }
		if not (box.w > 0 and box.h > 0) then error("the font has no ink for '" .. char .. "'") end
		return box
	end
	-- The digits are laid out on their ink (Model.icon_digit_layout), so every
	-- number sits on the icon's center; the font's own « 1 » gives the
	-- flat-digit band and its « I » the stem of the « 1 », drawn as a plain bar.
	local reference, stem = ink_of("1"), ink_of("I")
	if not frame.number:match("^%d+$") then error("the readout icon paints digits only") end
	local inks, widths = {}, {}
	for char in frame.number:gmatch("%d") do
		local box = char ~= "1" and ink_of(char) or false
		inks[#inks + 1] = { char = char, box = box }
		widths[#widths + 1] = box and box.w or stem.w
	end
	local row = Model.icon_digit_layout(widths, geometry.gap_px, reference.h, ICON_PX,
		geometry.available_px, geometry.min_width_scale)
	local text = Model.rgb(frame.text)
	cr:set_source_rgba(text.red, text.green, text.blue, 1)
	for i, glyph in ipairs(inks) do
		local left, width = row.lefts[i], row.widths[i]
		if glyph.box then
			-- Maps the glyph's ink onto its columns and the flat-digit band onto the row's.
			local sx = width / glyph.box.w
			layout:set_text(glyph.char, -1)
			cr:save()
			cr:translate(left - glyph.box.x * sx, row.top - reference.y * row.scale_y)
			cr:scale(sx, row.scale_y)
			cr:move_to(0, 0)
			PangoCairo.show_layout(cr, layout)
			cr:restore()
		else
			cr:rectangle(left, row.top, width, row.height)
			cr:fill()
		end
	end
	return surface:write_to_png(path) == "SUCCESS"
end

local function icon_dir()
	return ConfigPaths.data("tray_readout")
end

--- Writes the icon for `frame` and returns its path.
--- @param frame table
--- @return string|nil
local function write_icon(frame)
	local dir = icon_dir()
	if not Shell.run(SystemCommands.path("mkdir") .. " -p " .. Shell.quote(dir)) then
		Logger.error(LOG, "Cannot create '%s' — no tray readout icon.", dir)
		return nil
	end
	local next_flip = not _state.flip
	local path = dir .. (next_flip and "/wpm-a.png" or "/wpm-b.png")
	local painter = _painter or paint_png
	local ok, written = pcall(painter, frame, path)
	if not ok or written ~= true then
		Logger.error(LOG, "The tray readout icon could not be painted: %s.", tostring(ok and "refused" or written))
		return nil
	end
	return path, next_flip
end




-- =========================================
-- =========================================
-- ======= 3/ Lifecycle ====================
-- =========================================
-- =========================================

--- @return boolean
function M.is_running()
	return _state.running
end

local function remove_item()
	local Tray = tray()
	if _state.handle then
		if not Tray then return false end
		local called, removed = pcall(Tray.remove_item, _state.handle)
		if not called or removed ~= true then return false end
	end
	_state.handle = nil
	_state.last_key = nil
	_state.presentation = nil
	_state.pending = nil
	return true
end

local function start_readout(persist)
	if _state.running then return true end
	if not Constants.load() then
		Logger.error(LOG, "The shared canon could not be read — the tray readout stays off.")
		return false
	end
	if persist and not store_bool("visible", true) then
		Logger.error(LOG, "The visible state could not be persisted — the tray readout stays off.")
		return false
	end
	_state.running = true
	_state.last_update_s = nil
	Logger.info(LOG, "WPM tray readout started.")
	return true
end

--- Applies the persisted choices at boot.
--- @return boolean True when the readout is running after this call.
function M.restore()
	if _restore_debt or not Preferences.admit() then return false end
	local preferences = Preferences.snapshot()
	_state.use_colors = preferences[PREF_PATHS.colors]
	if not preferences[PREF_PATHS.visible] then return false end
	return start_readout(false)
end

function M.start()
	if _restore_debt or not Preferences.admit() then return false end
	return start_readout(true)
end

--- A refused native update may already have selected the new icon.
--- Retry that exact publication before either icon file can be reused.
--- @return boolean settled
local function settle_pending()
	if not _state.pending then return true end
	local pending, Tray = _state.pending, tray()
	if not Tray or not _state.handle then return false end
	local called, updated = pcall(Tray.update_item, _state.handle, clone(pending.presentation))
	if not called or updated ~= true then return false end
	_state.presentation, _state.last_key, _state.flip = pending.presentation, pending.key, pending.flip
	_state.pending = nil
	return true
end

--- Captures choices and presentation independently of the mutable native handle.
--- @return table snapshot Detached runtime state.
function M.configuration_snapshot()
	if _restore_debt or _state.pending then return nil end
	local copy = {}
	for key, value in pairs(_state) do
		if key ~= "handle" then copy[key] = clone(value) end
	end
	return copy
end

--- Applies native presentation without ordinary persistence or metric mutation.
--- @param candidate table Detached configuration snapshot.
--- @return boolean acknowledged Native presentation settled.
function M.apply_configuration(candidate)
	if type(candidate) ~= "table" or type(candidate.running) ~= "boolean"
		or type(candidate.use_colors) ~= "boolean" then return false end
	-- Copied before the panel changes: a state that cannot be copied touches nothing.
	local adopted = clone(candidate)
	local presentation = adopted.presentation
	if presentation ~= nil then
		if not candidate.running or type(presentation) ~= "table" or type(presentation.icon) ~= "string"
			or type(presentation.title) ~= "string" or type(presentation.active) ~= "boolean" then return false end
		local Tray = tray()
		local handle = ensure_item(presentation.icon)
		if not Tray or not handle then return false end
		local called, updated = pcall(Tray.update_item, handle, clone(presentation))
		if not called or updated ~= true then return false end
	elseif remove_item() ~= true then
		return false
	end
	local handle = _state.handle
	_state = adopted
	_state.handle = handle
	return true
end

--- Retains the exact inverse until native restoration acknowledges completion.
--- @return boolean restored
function M.retry_configuration_restore()
	if not _restore_debt then return true end
	local called, restored = pcall(M.apply_configuration, _restore_debt)
	if not called or restored ~= true then return false end
	_restore_debt = nil
	return true
end

--- @return boolean
function M.stop()
	if _restore_debt or not Preferences.admit() then return false end
	if not _state.running then return true end
	if not settle_pending() then return false end
	local candidate = M.configuration_snapshot()
	_restore_debt = M.configuration_snapshot()
	-- With no item on the panel, the next start publishes whatever it shows
	candidate.running, candidate.presentation, candidate.last_key = false, nil, nil
	if M.apply_configuration(candidate) ~= true or not store_bool("visible", false) then
		M.retry_configuration_restore()
		Logger.error(LOG, "The tray readout stop was refused; its previous state is retained for restoration.")
		return false
	end
	_restore_debt = nil
	Logger.info(LOG, "WPM tray readout stopped.")
	return true
end

--- @param enabled boolean
--- @return boolean
function M.set_use_source_colors(enabled)
	if _restore_debt or not Preferences.admit() then return false end
	local wanted = enabled and true or false
	if not store_bool("colors", wanted) then
		Logger.error(LOG, "The color state could not be persisted — it was not changed.")
		return false
	end
	_state.use_colors = wanted
	_state.last_key = nil
	return true
end

--- @return boolean
function M.uses_source_colors()
	return _state.use_colors
end

--- The readout's own tray item, created on first need.
ensure_item = function(icon)
	if _state.handle then return _state.handle end
	local Tray = tray()
	if not Tray or type(Tray.new_item) ~= "function" then return nil end
	-- No rows, as on macOS, where the readout does nothing on a click: the
	-- metrics menu is where it is switched off. The menu exists only because
	-- most panels do not show an item without one.
	_state.handle = Tray.new_item(ITEM_ID, icon, {})
	return _state.handle
end

--- Refreshes the readout. Called from the daemon's periodic tick.
--- @param stats table|nil From keystats.get_live_stats().
--- @param now_s number Monotonic seconds.
--- @param paused boolean|nil The script's pause: the readout hides, as on
---   Windows and macOS.
--- @return table|nil The frame shown, or nil when hidden.
function M.tick(stats, now_s, paused)
	if _restore_debt or not Preferences.admit() then return nil end
	if not _state.running then return nil end
	if paused ~= true and _state.last_update_s and (now_s - _state.last_update_s) < UPDATE_S then return nil end
	_state.last_update_s = now_s
	if not settle_pending() then return nil end
	local canon = Constants.load()
	if not canon then return nil end
	local frame = Model.menubar_frame(canon, stats, Widget.frame_options(now_s, _state.use_colors))
	local Tray = tray()
	if paused == true or not Model.menubar_visible(stats, frame.source, Widget.tooltip_visible()) then
		if _state.handle and Tray then
			local hidden = clone(_state.presentation or {})
			hidden.active = false
			local called, updated = pcall(Tray.update_item, _state.handle, { active = false })
			if not called or updated ~= true then
				_state.pending = { presentation = hidden, key = nil, flip = _state.flip }
				return nil
			end
			if _state.presentation then _state.presentation.active = false end
		end
		_state.last_key = nil
		return nil
	end
	local key = frame.number .. "|" .. tostring(frame.background)
	if key == _state.last_key then return frame end
	local icon, next_flip = write_icon(frame)
	if not icon then return nil end
	local handle = ensure_item(icon)
	if not handle or not Tray then return nil end
	local presentation = { icon = icon, title = frame.label, active = true }
	local called, updated = pcall(Tray.update_item, handle, presentation)
	if not called or updated ~= true then
		_state.pending = { presentation = clone(presentation), key = key, flip = next_flip }
		return nil
	end
	_state.presentation = presentation
	_state.last_key, _state.flip = key, next_flip
	return frame
end

--- Test seams.
function M._set_tray(value) _tray = value end
function M._set_painter(value) _painter = value end
function M._defaults()
	local copy = {}
	for key, value in pairs(DEFAULTS) do copy[key] = value end
	return copy
end
function M._reset()
	_restore_debt = nil
	_state.presentation = nil
	_state.pending = nil
	_state.running = false
	_state.use_colors = DEFAULTS.colors
	_state.handle = nil
	_state.last_update_s = nil
	_state.last_key = nil
	_state.flip = false
	_tray = nil
	_painter = nil
end

return M
