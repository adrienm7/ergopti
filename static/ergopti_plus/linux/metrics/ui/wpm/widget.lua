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
--- 4. Placed by hand, as on macOS: the Metrics menu's edit row keeps the widget
---    up over a simulated speed, draggable and resizable from its corner grip,
---    until its done button or the same row ends the edit. The default place
---    is the work area's corner, above a bottom panel that spans the screen
---    and holds the tray (shared model's default_placement).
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
	-- The size the user gave the pill, nil for the default (the canon size).
	scale = nil,
	-- The default size the cached default anchor was computed with.
	default_scale = nil,
	-- Placing the widget by hand: runtime state, never stored.
	editing = false,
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

--- The pill's saved size, inside the canon's bounds, or nil for the default.
local function stored_scale()
	local Storage, canon = storage(), Constants.load()
	if not Storage or not canon then return nil end
	return Model.clamp_scale(canon, Storage.get(canon.position.storage_scale, nil))
end

--- The size the pill is drawn at now.
local function current_scale()
	return _state.scale or _state.default_scale or 1
end

--- Publishes the place and, once resized, the size in one transaction.
--- @return boolean committed
local function store_placement()
	local canon = Constants.load()
	if not canon or not _state.anchor then return false end
	local x_key, y_key = position_keys()
	local updates = { [x_key] = _state.anchor.x, [y_key] = _state.anchor.y }
	if _state.scale then updates[canon.position.storage_scale] = _state.scale end
	return store_position(updates)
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
	-- An edited window holds the done bar above the frame, right-aligned.
	if frame.edit then x, y = x + frame.edit.frame_x, y + frame.edit.frame_y end
	local ax, ay = Model.anchor_from_origin(canon, frame, x, y)
	_state.anchor = { x = ax, y = ay }
	if not store_placement() then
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

--- The done button's label on the widget while it is being placed.
--- @return string
function M.edit_done_label()
	local ok, I18n = pcall(require, "core.i18n.engine.i18n")
	if not ok or type(I18n.get) ~= "function" then error("i18n is unavailable") end
	return I18n.get("menu.metrics.wpm_widget_edit_done")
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
	if Surface and type(Surface.on_edit_press) == "function" then Surface.on_edit_press(M._on_edit_press) end
	if Surface and type(Surface.on_resize) == "function" then Surface.on_resize(M._on_resize) end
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
	_state.scale = stored_scale()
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
	-- An edit belongs to the running widget and ends with it.
	candidate.running, candidate.shown, candidate.editing = false, false, false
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
	local canon = Constants.load()
	if not x_key or not canon or not store_position({}, { x_key, y_key, canon.position.storage_scale }) then
		Logger.error(LOG, "The widget's saved place and size could not be cleared.")
		return false
	end
	_state.anchor = nil
	_state.scale = nil
	_state.default_scale = nil
	_state.last_draw_s = nil
	Logger.info(LOG, "Widget position and size reset to the default.")
	return true
end

--- Starts or ends placing the widget by hand.
--- @param editing boolean
--- @return boolean committed True when the widget is in the asked state.
function M.set_editing(editing)
	if _restore_debt or not Preferences.admit() then return false end
	local wanted = editing == true
	if wanted and not _state.running then
		Logger.error(LOG, "WPM widget edit refused: the widget is not running.")
		return false
	end
	if _state.editing == wanted then return true end
	_state.editing = wanted
	_state.last_draw_s = nil
	Logger.info(LOG, wanted and "WPM widget edit started." or "WPM widget edit ended.")
	return true
end

--- @return boolean True while the widget is being placed by hand.
function M.is_editing()
	return _state.editing == true
end

--- What a press on the edited window does (surface callback).
--- @param x number Window coordinates.
--- @param y number
--- @return string "done", "resize" or "move"
function M._on_edit_press(x, y)
	local frame = _state.last_frame
	if not _state.editing or not frame or not frame.edit then return "move" end
	local kind = Model.edit_hit(frame.edit, x, y)
	if kind == "done" then M.set_editing(false) end
	if kind == "resize" then _state.resize_from = { scale = current_scale(), anchor = clone(_state.anchor) } end
	return kind
end

--- Follows the grip: the frame keeps its top-left while its size follows the
--- pointer; the release saves place and size (surface callback).
--- @param dx number Pointer travel since the press.
--- @param dy number
--- @param finished boolean True on release.
function M._on_resize(dx, dy, finished)
	local canon, from, frame = Constants.load(), _state.resize_from, _state.last_frame
	if not canon or not from or not frame or not from.anchor then return end
	local scale = Model.resize_scale(canon, from.scale, dx, dy)
	if not scale then return end
	local old = Model.scale_frame(frame, from.scale / (frame.scale or 1))
	local origin_x, origin_y = Model.frame_origin(canon, old, from.anchor.x, from.anchor.y)
	local resized = Model.scale_frame(frame, scale / (frame.scale or 1))
	local ax, ay = Model.anchor_from_origin(canon, resized, origin_x, origin_y)
	_state.scale = scale
	_state.anchor = { x = ax, y = ay }
	_state.last_draw_s = nil
	if finished then
		_state.resize_from = nil
		if not store_placement() then
			Logger.error(LOG, "The widget's new size could not be saved — it returns to the last one on restart.")
		end
	end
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
	-- While the user places the widget it shows a simulated speed, so it looks
	-- as it will while typing.
	if _state.editing then stats = { wpm = Model.simulated_wpm(canon, now_s), source_holds = {} } end
	local source = Model.active_source(stats, HOLD_S, now_s, canon)
	local wpm = tonumber(stats and stats.wpm) or 0
	Model.push_history(canon, _state.history, wpm, source)

	local show = Model.widget_visible({
		wpm = wpm, source = source, tooltip_visible = M.tooltip_visible(), now_s = now_s,
		last_input_s = stats and stats.last_input_time, last_break_s = stats and stats.last_break_time,
		last_mouse_s = _state.last_mouse_s,
		idle_hide_s = IDLE_HIDE_S,
	})
	-- A drag moves the pointer; the widget the user is holding must not vanish,
	-- nor the one being placed.
	if Surface.is_dragging() or _state.editing then show = true end
	if not show then
		if _state.shown then hide() end
		return nil
	end

	local frame = _state.graph and Model.graph_frame(canon, _state.history, stats, opts)
		or Model.compact_frame(canon, stats, opts)
	local screen = Surface.screen_frame()
	if not screen then
		Logger.debug(LOG, "No screen geometry yet — nothing drawn.")
		return nil
	end
	-- The default sits in the work area's corner, above a bottom panel; without
	-- a work area the whole monitor is visible.
	local default_x, default_y, default_scale = Model.default_placement(canon, screen, Surface.work_area())
	_state.default_scale = default_scale
	if not _state.anchor then
		if _state.scale then
			-- A saved size on the default place keeps the default's bottom-right.
			local pill_w, pill_h = Model.pill_size(canon)
			default_x = default_x + pill_w * (default_scale - _state.scale)
			default_y = default_y + pill_h * (default_scale - _state.scale)
		end
		_state.anchor = { x = default_x, y = default_y }
	else
		-- A place saved on a monitor that is gone comes back onto one.
		local x, y = Model.clamp_anchor(canon, _state.anchor.x, _state.anchor.y, current_scale(),
			Surface.monitor_frames())
		_state.anchor = { x = x, y = y }
	end
	frame = Model.scale_frame(frame, current_scale())
	local x, y = Model.frame_origin(canon, frame, _state.anchor.x, _state.anchor.y)
	if _state.editing then
		frame.edit = Model.edit_layout(canon, frame)
		frame.edit.style = Model.edit_style(canon)
		frame.edit.label = M.edit_done_label()
		x, y = x - frame.edit.frame_x, y - frame.edit.frame_y
	end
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
	_state.scale = nil
	_state.default_scale = nil
	_state.editing = false
	_state.resize_from = nil
	_state.history = {}
	_state.last_mouse_s = 0
	_state.last_draw_s = nil
	_state.last_frame = nil
	_state.shown = false
	_surface = nil
end

return M
