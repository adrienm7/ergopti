--- metrics/ui/wpm/widget.lua

--- ==============================================================================
--- MODULE: Floating WPM Widget (Linux)
--- DESCRIPTION:
--- The small always-on-top readout of the live typing speed, as on macOS: a
--- pill with the number over its unit, or a graph of the last seconds, coloured
--- by where the text came from, shown while typing, hidden when the user goes
--- back to the mouse, and left wherever the user drags it.
---
--- FEATURES & RATIONALE:
--- 1. Everything it decides is shared. What to draw, in which colour, when to
---    show and where by default comes from _shared/metrics/engine/wpm_widget_model.lua
---    and _shared/metrics/data/wpm_widget/constants.toml, the same code and file
---    macOS uses; this module holds only the user's choices and the timing.
--- 2. It really draws. It used to call a renderer function that did not exist,
---    read a stats table that carried no speed and no source, and so drew
---    nothing on any desktop while its menu row ticked.
--- 3. Only a CHANGE from the shipped default is stored. Persisting the default
---    too would freeze today's default for everyone who ever toggled a row.
--- ==============================================================================

local M = {}
local TableUtil = require("core.text.engine.table_util")

local Logger    = require("core.logger.engine.shim")
local Constants = require("metrics.engine.wpm.constants")
local Timings   = require("core.timing.engine.timings")
local Manifest  = require("menu.engine.manifest_reader")
local Preferences = require("metrics.engine.preferences")
local Model     = require("metrics.engine.wpm_widget_model")
local ConfigKeys = require("settings.engine.keys")

local LOG = "metrics.ui.wpm.widget"

local PREF_PATHS = {
	visible = ConfigKeys.KEY.METRICS_WPM_WIDGET_VISIBLE,
	source_colors = ConfigKeys.KEY.METRICS_WPM_WIDGET_COLORS,
	graph = ConfigKeys.KEY.METRICS_WPM_WIDGET_GRAPH,
}


-- Where the pill was left is kept in Storage under the two keys the shared
-- canon names ([position]), the same on every driver.

-- The refresh, colour hold and idle hide, from the shared timings.
local UPDATE_S    = Timings.sec("ui", "wpm_widget_update_ms")
local HOLD_S      = Timings.sec("ui", "wpm_color_hold_ms")
local IDLE_HIDE_S = Timings.sec("ui", "wpm_widget_idle_hide_ms")

--- The manifest's shipped answer for one setting.
--- @param path string
--- @return boolean
local function shipped(path)
	local value = Manifest.default_for(path)
	if type(value) ~= "boolean" then error("no boolean manifest default for " .. path) end
	return value
end

local DEFAULTS = {
	visible = shipped(ConfigKeys.KEY.METRICS_WPM_WIDGET_VISIBLE),
	source_colors = shipped(ConfigKeys.KEY.METRICS_WPM_WIDGET_COLORS),
	graph = shipped(ConfigKeys.KEY.METRICS_WPM_WIDGET_GRAPH),
}

local _state = {
	running = false,
	use_source_colors = DEFAULTS.source_colors,
	graph = DEFAULTS.graph,
	anchor = nil,
	history = {},
	last_mouse_s = 0,
	last_draw_s = nil,
	last_frame = nil,
	shown = false,
}

-- The drawing surface; replaceable by tests.
local _surface = nil
local _restore_debt = nil
local _hide_pending = false

local clone = TableUtil.deep_copy




-- =========================================
-- =========================================
-- ======= 1/ Choices ======================
-- =========================================
-- =========================================

local function storage()
	local ok, Storage = pcall(require, "core.fs.adapters.storage")
	if not ok or type(Storage) ~= "table" then return nil end
	return Storage
end

--- Publishes both position coordinates through one acknowledged storage transaction.
--- @param updates table Position values to store.
--- @param deletions table|nil Position keys to clear in the same publication.
--- @return boolean committed
local function store_position(updates, deletions)
	local Storage = storage()
	if not Storage or type(Storage.set_many) ~= "function" then return false end
	local called, committed = pcall(Storage.set_many, updates, deletions)
	return called and committed == true
end


--- Persists one canonical sparse boolean.
--- @param key string Readout preference name.
--- @param value boolean Desired value.
--- @return boolean committed
local function store_bool(key, value)
	return Preferences.set(assert(PREF_PATHS[key]), value)
end

--- The two Storage keys of the saved place, from the shared canon.
--- @return string|nil x_key, string|nil y_key Nil when the canon is unusable.
local function position_keys()
	local canon = Constants.load()
	if not canon then return nil, nil end
	return canon.position.storage_x, canon.position.storage_y
end

local function finite(value)
	return type(value) == "number" and value == value and value ~= math.huge and value ~= -math.huge
end

--- The pill's saved top-left corner, or nil for the default place.
local function stored_anchor()
	local Storage = storage()
	local x_key, y_key = position_keys()
	if not Storage or not x_key then return nil end
	local x, y = tonumber(Storage.get(x_key, nil)), tonumber(Storage.get(y_key, nil))
	if not finite(x) or not finite(y) then return nil end
	return { x = x, y = y }
end

local function surface()
	if _surface then return _surface end
	local ok, Surface = pcall(require, "metrics.adapters.wpm_surface")
	if not ok or type(Surface) ~= "table" then return nil end
	_surface = Surface
	return _surface
end

--- Keeps the place the user dropped the widget at.
--- @param x number The dropped frame's top-left corner.
--- @param y number
local function on_moved(x, y)
	if not finite(x) or not finite(y) or _restore_debt or not Preferences.admit() then return end
	local frame = _state.last_frame
	local canon = Constants.load()
	if not frame or not canon then return end
	local ax, ay = Model.anchor_from_origin(canon, frame, x, y)
	_state.anchor = { x = ax, y = ay }
	local x_key, y_key = position_keys()
	if not store_position({ [x_key] = ax, [y_key] = ay }) then
		Logger.error(LOG, "The widget's new place could not be saved — it returns to the last one on restart.")
		return
	end
	Logger.debug(LOG, "Widget moved to %d,%d.", ax, ay)
end




-- =========================================
-- =========================================
-- ======= 2/ Colours and text =============
-- =========================================
-- =========================================

--- A hotstring group's colour: its TOML _meta.color plus the user's override.
--- @param group string
--- @return string|nil
local function group_colour(group)
	local ok, Config = pcall(require, "hotstrings.engine.catalogue.config")
	if not ok or type(Config) ~= "table" or type(Config.resolve) ~= "function" then return nil end
	local ledger = Constants.ledger()
	if not ledger then return nil end
	-- A dictionary source takes its category's colour (Model.colour_group).
	local resolved = Config.resolve(Model.colour_group(group, ledger), nil)
	return type(resolved) == "table" and resolved.color or nil
end

--- The unit under the number, in the user's language, as on macOS and Windows.
local function unit_label()
	local ok, I18n = pcall(require, "core.i18n.engine.i18n")
	if not ok or type(I18n.get) ~= "function" then error("i18n is unavailable") end
	return I18n.get("menu.metrics.wpm_unit")
end

--- The options every readout frame is computed with — the tray readout's too.
--- @param now_s number
--- @param use_colors boolean
--- @return table
function M.frame_options(now_s, use_colors)
	return {
		now_s = now_s,
		hold_s = HOLD_S,
		use_colors = use_colors,
		resolve = group_colour,
		unit = unit_label(),
	}
end

--- Whether a hotstring preview or an AI suggestion is on screen: the readouts
--- stay up while one is.
--- @return boolean
function M.tooltip_visible()
	local ok, Preview = pcall(require, "core.ui.ui.tooltip.preview")
	if ok and type(Preview) == "table" and type(Preview.is_visible) == "function" and Preview.is_visible() then
		return true
	end
	local ok_llm, Llm = pcall(require, "core.ui.ui.tooltip.llm")
	return ok_llm and type(Llm) == "table" and type(Llm.is_showing) == "function" and Llm.is_showing() == true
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

local function start_widget(persist)
	if _state.running then return true end
	if not Constants.load() then
		Logger.error(LOG, "The shared canon could not be read — the widget stays off.")
		return false
	end
	if persist and not store_bool("visible", true) then
		Logger.error(LOG, "The visible state could not be persisted — the widget stays off.")
		return false
	end
	local Surface = surface()
	if Surface and type(Surface.on_moved) == "function" then Surface.on_moved(on_moved) end
	_state.running = true
	_state.last_draw_s = nil
	_state.last_frame = nil
	Logger.info(LOG, "WPM widget started (%s).", _state.graph and "graph" or "compact")
	return true
end

--- Applies the persisted choices and shows the widget if it was left on.
--- @return boolean True when the widget is running after this call.
function M.restore()
	if _restore_debt or not Preferences.admit() then return false end
	local preferences = Preferences.snapshot()
	_state.use_source_colors = preferences[PREF_PATHS.source_colors]
	_state.graph = preferences[PREF_PATHS.graph]
	_state.anchor = stored_anchor()
	local visible = preferences[PREF_PATHS.visible]
	Logger.info(LOG, "Restored: visible=%s, source colours=%s, graph=%s.",
		tostring(visible), tostring(_state.use_source_colors), tostring(_state.graph))
	if not visible then return false end
	return start_widget(false)
end

function M.start()
	if _restore_debt or not Preferences.admit() then return false end
	return start_widget(true)
end

local function hide()
	local Surface = surface()
	if Surface and type(Surface.hide) == "function" then
		local called, hidden = pcall(Surface.hide)
		if not called or hidden ~= true then _hide_pending = true; return false end
	elseif _state.shown then
		_hide_pending = true
		return false
	end
	_hide_pending = false
	_state.shown = false
	return true
end

--- Captures the exact frame and choices without writing preferences.
--- @return table snapshot Detached runtime state.
function M.configuration_snapshot()
	if _restore_debt or _hide_pending then return nil end
	return clone(_state)
end

--- Applies a complete runtime image; its transaction owns compensation.
--- @param candidate table Detached configuration snapshot.
--- @return boolean acknowledged Native visibility settled.
function M.apply_configuration(candidate)
	if type(candidate) ~= "table" then return false end
	for _, key in ipairs({ "running", "shown", "graph", "use_source_colors" }) do
		if type(candidate[key]) ~= "boolean" then return false end
	end
	if type(candidate.history) ~= "table" or (candidate.shown and not candidate.running) then return false end
	if candidate.shown then
		if type(candidate.last_frame) ~= "table" or type(candidate.anchor) ~= "table" then return false end
		local Surface, canon = surface(), Constants.load()
		if not Surface or not canon then return false end
		local x, y = Model.frame_origin(canon, candidate.last_frame, candidate.anchor.x, candidate.anchor.y)
		local called, drawn = pcall(Surface.draw, clone(candidate.last_frame), x, y)
		if not called or drawn ~= true then return false end
		_hide_pending = false
	elseif hide() ~= true then
		return false
	end
	_state = clone(candidate)
	return true
end

--- Retries an exact inverse retained after an ordinary stop failed.
--- @return boolean restored
function M.retry_configuration_restore()
	if not _restore_debt then return true end
	local called, restored = pcall(M.apply_configuration, _restore_debt)
	if not called or restored ~= true then return false end
	_restore_debt = nil
	return true
end

--- Stops the widget and hides its window.
--- @return boolean
function M.stop()
	if _restore_debt or not Preferences.admit() then return false end
	if not _state.running then return true end
	_restore_debt = clone(_state)
	local candidate = clone(_state)
	candidate.running, candidate.shown = false, false
	if M.apply_configuration(candidate) ~= true or not store_bool("visible", false) then
		M.retry_configuration_restore()
		Logger.error(LOG, "The widget stop was refused; its previous state is retained for restoration.")
		return false
	end
	_restore_debt = nil
	Logger.info(LOG, "WPM widget stopped.")
	return true
end

--- @param enabled boolean
--- @return boolean
function M.set_use_source_colors(enabled)
	if _restore_debt or not Preferences.admit() then return false end
	local wanted = enabled and true or false
	if not store_bool("source_colors", wanted) then
		Logger.error(LOG, "The source-colour state could not be persisted — it was not changed.")
		return false
	end
	_state.use_source_colors = wanted
	_state.last_draw_s = nil
	return true
end

--- @return boolean
function M.uses_source_colors()
	return _state.use_source_colors
end

--- Switches between the pill and the real-time graph.
--- @param enabled boolean
--- @return boolean
function M.set_graph(enabled)
	if _restore_debt or not Preferences.admit() then return false end
	local wanted = enabled and true or false
	if not store_bool("graph", wanted) then
		Logger.error(LOG, "The graph state could not be persisted — it was not changed.")
		return false
	end
	_state.graph = wanted
	_state.last_draw_s = nil
	return true
end

--- @return boolean
function M.uses_graph()
	return _state.graph
end

--- Puts the widget back in its default place.
--- @return boolean
function M.reset_position()
	if _restore_debt or not Preferences.admit() then return false end
	local x_key, y_key = position_keys()
	if not x_key or not store_position({}, { x_key, y_key }) then
		Logger.error(LOG, "The widget's saved place could not be cleared.")
		return false
	end
	_state.anchor = nil
	_state.last_draw_s = nil
	Logger.info(LOG, "Widget position reset to the default place.")
	return true
end




-- =========================================
-- =========================================
-- ======= 4/ The refresh ==================
-- =========================================
-- =========================================

--- Captures pointer activity at its callback time, before a later key can arrive.
--- Polling position during rendering reverses mouse-then-key order within a tick.
--- @param kind string Native pointer event kind.
--- @param value number|nil Native value.
--- @param now_s number Monotonic seconds.
function M.observe_pointer(kind, value, now_s)
	if kind == "press" or kind == "absolute_motion" or (kind == "motion" and value ~= 0) then
		_state.last_mouse_s = now_s
	end
end

--- Refreshes the widget. Called from the daemon's periodic tick; it redraws
--- at the shared refresh rate however often it is called.
--- @param stats table|nil From keystats.get_live_stats().
--- @param now_s number Monotonic seconds.
--- @param paused boolean|nil The script's pause: the widget hides at once, as
---   on Windows and macOS.
--- @return table|nil The frame drawn, for tests and diagnostics.
function M.tick(stats, now_s, paused)
	if _restore_debt or not Preferences.admit() then return nil end
	if not _state.running then return nil end
	if _hide_pending and not hide() then return nil end
	if paused == true then
		if _state.shown then hide() end
		return nil
	end
	if _state.last_draw_s and (now_s - _state.last_draw_s) < UPDATE_S then return nil end
	_state.last_draw_s = now_s
	local canon = Constants.load()
	local Surface = surface()
	if not canon or not Surface or not Surface.is_available() then return nil end

	local opts = M.frame_options(now_s, _state.use_source_colors)
	local source = Model.active_source(stats, HOLD_S, now_s, canon)
	local wpm = tonumber(stats and stats.wpm) or 0
	Model.push_history(canon, _state.history, wpm, source)

	local show = Model.widget_visible({
		wpm = wpm, source = source, tooltip_visible = M.tooltip_visible(), now_s = now_s,
		last_input_s = stats and stats.last_input_time, last_break_s = stats and stats.last_break_time,
		last_mouse_s = _state.last_mouse_s,
		idle_hide_s = IDLE_HIDE_S,
	})
	-- A drag moves the pointer; the widget the user is holding must not vanish.
	if Surface.is_dragging() then show = true end
	if not show then
		if _state.shown then hide() end
		return nil
	end

	local frame = _state.graph and Model.graph_frame(canon, _state.history, stats, opts)
		or Model.compact_frame(canon, stats, opts)
	if not _state.anchor then
		local screen = Surface.screen_frame()
		if not screen then
			Logger.debug(LOG, "No screen geometry yet — nothing drawn.")
			return nil
		end
		local x, y = Model.default_anchor(canon, screen)
		_state.anchor = { x = x, y = y }
	end
	local x, y = Model.frame_origin(canon, frame, _state.anchor.x, _state.anchor.y)
	_state.last_frame = frame
	-- The surface can become visible before a later native draw step refuses.
	-- Treat that attempt as shown until an acknowledged hide proves otherwise.
	_state.shown = true
	local called, drawn = pcall(Surface.draw, frame, x, y)
	if not called or drawn ~= true then
		hide()
		return nil
	end
	return frame
end

--- Test seam: replaces the drawing surface.
--- @param value table|nil
function M._set_surface(value)
	_surface = value
end

--- Test seam: the shipped answers.
--- @return table
function M._defaults()
	local copy = {}
	for key, value in pairs(DEFAULTS) do copy[key] = value end
	return copy
end

--- Clears module state. Tests only.
function M._reset()
	_restore_debt = nil
	_hide_pending = false
	_state.running = false
	_state.use_source_colors = DEFAULTS.source_colors
	_state.graph = DEFAULTS.graph
	_state.anchor = nil
	_state.history = {}
	_state.last_mouse_s = 0
	_state.last_draw_s = nil
	_state.last_frame = nil
	_state.shown = false
	_surface = nil
end

return M
