--- metrics/ui/wpm/widget.lua

--- ==============================================================================
--- MODULE: WPM Floating Widget UI
--- DESCRIPTION:
--- Renders a floating canvas showing the current typing speed (WPM), with an
--- optional real-time line graph of recent history.
---
--- FEATURES & RATIONALE:
--- 1. Pure Canvas: Uses hs.canvas for high-performance, low-overhead rendering
---    without the need for an embedded webview.
--- 2. Autonomous Polling: Manages its own lifecycle and history array.
--- 3. Dynamic Styling: Visual feedback changes color based on the typing source.
--- 4. Effective WPM: Displays the net typing speed, visualizing productivity spikes.
--- 5. VoiceOver: a canvas cannot carry the accessible name the Windows widget
---    gets, so a running VoiceOver hears the burst's last speed once, when the
---    widget hides; never per refresh, and nothing without VoiceOver.
--- 6. Placing by hand: the Metrics menu's edit row keeps the widget up over a
---    simulated speed, draggable, resizable from its corner grip, with a done
---    button above it, until that button or the same row ends the edit.
--- 7. Beside the Dock: the default place is the empty strip right of a bottom
---    Dock, exactly as tall as the Dock and never over it, from the Dock's
---    frame (adapters/dock_frame) and the shared model's dock_placement; any
---    other Dock falls back to the visible frame's corner. The choice is
---    logged each time it changes.
--- ==============================================================================

local M = {}

local hs         = hs
local keystats  = require("metrics.engine")
local WPMShared  = require("metrics.ui.wpm.shared")
local Logger     = require("core.logger.engine.logger")
local Paths      = require("core.fs.engine.paths")
local GraphicsRenderer = require("core.ui.adapters.graphics_renderer")
local Storage = require("core.fs.adapters.storage")
local SystemA11y = require("core.ui.adapters.system_accessibility")
local TimerScheduler = require("core.events.timer_scheduler")
local Timings = require("core.timing.engine.timings")
local TomlCodec = require("core.text.engine.toml_codec")
-- What the readouts decide — colours, frames, the graph, the default place —
-- shared with the Linux driver.
local WPMModel = require("metrics.engine.wpm_widget_model")
local DockFrame = require("metrics.adapters.dock_frame")

local LOG = "wpm_widget"

-- An AppKit text line is about 1.25 em high: hs.canvas text has no vertical
-- centring, so the done label is centred in its button from that height.
local TEXT_LINE_EM = 1.25

--- Returns true when the given path exists and is a readable file.
--- @param path string File path.
--- @return boolean
local function file_exists(path)
	if type(path) ~= "string" or path == "" then return false end
	local f = io.open(path, "r")
	if not f then return false end
	f:close()
	return true
end

--- Resolves an absolute shared constants path.
--- Priority: module-relative -> hs.configdir-relative -> upward search.
--- Resolves the absolute path to a shared resource file (fail-fast).
--- Priority: module-relative > upward search > ERROR
--- Passes the first path that exists; logs ERROR and returns nil if none found.
--- @param rel string Relative path under apps/ergoptia/src/_shared/.
--- @return string|nil Absolute path if found, nil if missing (ERROR logged).
local function resolve_shared_constants_path(rel)
	-- Resolved through the single shared-tree resolver (Paths.shared), which
	-- performs the dual-root upward walk — robust to dev checkouts, packaged
	-- .app builds and symlinked ~/.hammerspoon setups alike.
	local path = Paths.shared(rel)
	if path and file_exists(path) then
		Logger.debug(LOG, "resolve_shared_constants_path('%s'): resolved via Paths.shared.", rel)
		return path
	end

	-- FAIL FAST: path not found — do not silently degrade.
	Logger.error(LOG, "resolve_shared_constants_path('%s'): file not found after all attempts.", rel)
	return nil
end





-- ================================
-- ================================
-- ======= 1/ Configuration =======
-- ================================
-- ================================

-- Reads the shared canon (_shared/metrics/data/wpm_widget/constants.toml, checked
-- key by key by the shared model) and the refresh, hold and idle timings.
-- Fails SOFT per field: an unusable canon logs an ERROR and leaves every canon
-- field nil rather than raising at module load, where the require-time pcall in
-- menu_metrics would silently drop the whole widget.
local function _load_shared_const()
	local path = resolve_shared_constants_path("metrics/data/wpm_widget/constants.toml")
	local canon, err = nil, "not found"
	if path then canon, err = WPMModel.load(path, TomlCodec.decode, require("core.fs.adapters.file_system").read) end
	if not canon then
		Logger.error(LOG, "_load_shared_const: the WPM canon is unusable (%s) — widget non-functional.", tostring(err))
	end

	local function timing_s(key)
		local ok, value = pcall(Timings.sec, "ui", key)
		if not ok then
			Logger.error(LOG, "_load_shared_const: missing timing [ui].%s — leaving nil.", key)
			return nil
		end
		return value
	end

	local compact = canon and canon.compact or {}
	local colors  = canon and canon.colors or {}
	return {
		canon                 = canon,
		compact_width         = compact.width,
		compact_height_number = compact.height_number,
		compact_height_gap    = compact.height_gap,
		compact_height_unit   = compact.height_unit,
		compact_unit_darken   = compact.unit_strip_darken_factor,
		color_bg_manual       = colors.bg_manual,
		color_bg_idle         = colors.bg_idle,
		color_txt_active_alpha = canon and canon.transparency.alpha_active / 255 or nil,
		idle_hide_s           = timing_s("wpm_widget_idle_hide_ms"),
		source_color_duration = timing_s("wpm_color_hold_ms"),
		update_s              = timing_s("wpm_widget_update_ms"),
		-- Read directly: the Dock reader cannot run without them, so a missing
		-- key fails the load instead of leaving the widget half-configured.
		dock_recheck_s        = Timings.sec("ui", "wpm_dock_recheck_ms"),
		dock_ax_timeout_s     = Timings.sec("ui", "wpm_dock_ax_timeout_ms"),
	}
end

-- Exposed for the shared-constants regression test (test_wpm_shared_constants):
-- it asserts every value is sourced from the shared canon, with no re-typed
-- literal default in this loader.
M._load_shared_const = _load_shared_const

local CONFIG     = _load_shared_const()
-- The Dock's frame, read through Accessibility and cached per screen geometry.
local _dock_frame = DockFrame.new({
	recheck_s = CONFIG.dock_recheck_s, timeout_s = CONFIG.dock_ax_timeout_s,
})
-- The last placement logged, so a change is logged once and not per refresh.
local _logged_placement = nil
local IDLE_HIDE_S = CONFIG.idle_hide_s






-- ========================
-- ========================
-- ======= 2/ State =======
-- ========================
-- ========================

local _canvas            = nil
local _canvas_releasing  = false
local _timer             = nil
local _mouse_tap         = nil   -- hs.eventtap watching mouse/touchpad events
local _running           = false -- true between start() and stop(); guards redundant restarts
-- A failed pause rollback can leave the runtime stopped while the pre-pause
-- intent is still owed. Keep that ownership outside `_running` so a later
-- pause transaction inventories this surface again and can finish restoring it.
local _pause_restore_pending = false
local _generation        = 0
local _wpm_history       = {}
local _show_graph        = false
local _use_source_colors = true
local _last_mouse_sec    = 0    -- wall clock of the last mouse/touchpad event
-- The speed the visible canvas last drew ("72 WPM"), nil while it is hidden.
-- A canvas has no accessibility element VoiceOver could read, and the speed
-- changes every refresh: the burst's last speed is said once, when it hides.
local _shown_readout     = nil

-- Current-cycle canvas geometry, shared with the mouseCallback closure below.
-- The closure is created ONCE, the first time update_widget_body() creates
-- _canvas — but canvas_width/compact_w/compact_h are plain locals re-declared
-- on every subsequent call. A closure that captured those locals directly
-- would keep reading the values from the single call that happened to create
-- the canvas, forever — including after the user toggles graph mode, at which
-- point a drag's mouseUp position math (target compact-anchor conversion)
-- would use stale dimensions from a completely different mode. Routing both
-- the read (mouseCallback) and the write (every update_widget_body cycle)
-- through this same table keeps the closure's view of geometry current.
local _canvas_geom = { canvas_width = 0, canvas_height = 0, compact_w = 0, compact_h = 0 }

-- Saved position: top-left of the compact mode widget; nil = recalculate default.
-- Persisted across sessions via hs.settings so drag survives a Hammerspoon reload.
-- The two keys come from the shared canon ([position]), the same on every driver.
local _SETTINGS_X = CONFIG.canon and CONFIG.canon.position.storage_x
local _SETTINGS_Y = CONFIG.canon and CONFIG.canon.position.storage_y
-- Coerce with tonumber: a corrupt / hand-edited plist can return a STRING here,
-- which is only guarded by `if not _pos_x` downstream (a non-empty string passes)
-- and then flows into arithmetic (_pos_x + compact_w …) and hs.canvas geometry,
-- raising in the timer/layout callback (swallowed to the HS Console). tonumber
-- yields nil for a non-numeric value so the existing default-recompute fires.
local _pos_x      = _SETTINGS_X and tonumber(Storage.get(_SETTINGS_X)) or nil
local _pos_y      = _SETTINGS_Y and tonumber(Storage.get(_SETTINGS_Y)) or nil
local function finite_coordinate(value)
	return type(value) == "number" and value == value and value ~= math.huge and value ~= -math.huge
end
if not finite_coordinate(_pos_x) or not finite_coordinate(_pos_y) then _pos_x, _pos_y = nil, nil end

-- The size the user gave the pill (a factor of the canon size), saved beside
-- the place; nil = the default size, which follows a bottom Dock. A value the
-- canon's bounds refuse (corrupt, hand-edited) reads as no saved size.
local _SETTINGS_SCALE = CONFIG.canon and CONFIG.canon.position.storage_scale
local _scale = _SETTINGS_SCALE and CONFIG.canon and WPMModel.clamp_scale(CONFIG.canon, Storage.get(_SETTINGS_SCALE)) or nil

-- True while the user places the widget from the Metrics menu. Never stored:
-- an edit belongs to the running widget and ends with it.
local _editing = false
-- The edit surface's layout in the current cycle (edit_layout), for hit tests.
local _edit_layout = nil

-- Drag state. _drag_kind is "move" or "resize"; a resize keeps the frame's
-- top-left where it was and starts from the size the drag began with.
local _drag_start_mouse = nil
local _drag_start_frame = nil
local _drag_kind        = nil
local _drag_start_scale = nil
local _drag_origin      = nil

--- The pointer's place on the desktop, read by every drag step.
--- @return table { x, y }
local function pointer_position()
	return hs.mouse.absolutePosition()
end

--- Revokes a drag whose mouseUp belongs to the current canvas lifecycle.
local function clear_drag_lease()
	_drag_start_mouse = nil
	_drag_start_frame = nil
	_drag_kind        = nil
	_drag_start_scale = nil
	_drag_origin      = nil
end





-- ===================================
-- ===================================
-- ======= 3/ Canvas Rendering =======
-- ===================================
-- ===================================

-- Forward declaration: update_widget() (the pcall wrapper) is defined before its
-- body so the body can be a plain local function referenced by name below.
local update_widget_body

-- The frame origin and size the last cycle drew, for drags and their saves.
local _drawn = { origin_x = 0, origin_y = 0, scale = 1 }

local function is_current(generation)
	return _running and generation == _generation
end

--- Polls the engine and redraws the canvas.
--- Wrapped end-to-end in a pcall (mirrors tooltip_hotstring.lua / tooltip_llm.lua):
--- this runs on a bare hs.timer callback with no caller to catch a raised error,
--- and there is no hs.uncaughtErrorHandler anywhere in the tree, so an unguarded
--- fault here would silently kill the 0.2 s timer with nothing in the file logger.
local function update_widget(generation)
	if not is_current(generation) then return false end
	local ok, err = pcall(update_widget_body, generation)
	if not ok then Logger.error(LOG, "Crash during widget update: " .. tostring(err) .. ".") end
	return ok and err ~= false and is_current(generation)
end

--- Actual widget-update body, wrapped by update_widget() above.
update_widget_body = function(generation)
	local stats = keystats.get_live_stats()
	if not is_current(generation) then return false end
	local now = hs.timer.absoluteTime() / 1000000000
	-- While the user places the widget, it shows a simulated speed instead of
	-- the real one, so it looks as it will while typing.
	if _editing and CONFIG.canon then
		stats = { wpm = WPMModel.simulated_wpm(CONFIG.canon, now), source_holds = {} }
	end
	local display_wpm = stats.wpm or 0
	local active_source = WPMShared.get_active_source(stats, CONFIG.source_color_duration, now)
	if not is_current(generation) then return false end

	local ok_tooltip, tooltip = pcall(require, "core.ui.ui.tooltip")
	local tooltip_visible = false
	if ok_tooltip and type(tooltip) == "table" and type(tooltip.is_visible) == "function" then
		tooltip_visible = tooltip.is_visible()
	end
	if not is_current(generation) then return false end

	local canon = CONFIG.canon
	if not canon then return false end
	local frame_opts = {
		now_s = now,
		hold_s = CONFIG.source_color_duration,
		use_colors = _use_source_colors,
		resolve = WPMShared.resolve_group_hex,
		unit = WPMShared.unit_label(),
	}
	if not is_current(generation) then return false end

	-- One sample per refresh for the graph, and the shared rule for showing:
	-- while text appears or a preview is up, and briefly after — unless the
	-- mouse moved since the last keystroke.
	WPMModel.push_history(canon, _wpm_history, display_wpm, active_source)
	local show
	show = WPMModel.widget_visible({
		wpm = display_wpm, source = active_source, tooltip_visible = tooltip_visible, now_s = now,
		last_input_s = stats.last_input_time, last_break_s = stats.last_break_time,
		last_mouse_s = _last_mouse_sec, idle_hide_s = IDLE_HIDE_S,
	})

	-- The pointer belongs to the canvas while its drag is in progress, and the
	-- widget stays up for as long as it is being placed.
	if _drag_start_mouse or _editing then show = true end

	if show then
		-- hs.screen.mainScreen() is documented as possibly returning nil (e.g. no
		-- display attached, or a display-reconfiguration race) — dereferencing it
		-- unconditionally would raise inside this pcall-wrapped body every 0.2 s
		-- until a screen reappears. Skip this cycle instead of crashing.
		local screen = hs.screen.mainScreen()
		if not is_current(generation) then return false end
		if not screen then
			Logger.error(LOG, "update_widget: hs.screen.mainScreen() returned nil — skipping this cycle.")
			return
		end
		local full_frame = screen:fullFrame()
		local visible_frame = screen:frame()
		local screens = {}
		for _, each in ipairs(hs.screen.allScreens() or {}) do screens[#screens + 1] = each:frame() end
		if not is_current(generation) then return false end

		-- The frame's place and size. The default is recomputed from the current
		-- display and Dock each cycle (the Dock's frame is cached per screen
		-- geometry, dock_frame.lua): a cached default would stay outside the
		-- desktop after a display shrink, and would miss a Dock that moved. A
		-- saved place is brought back onto a screen that still exists, so an
		-- unplugged display never strands the widget.
		local mode = _show_graph and "graph" or "compact"
		local dock, dock_reason = _dock_frame.frame(DockFrame.screen_key(full_frame, visible_frame))
		if not is_current(generation) then return false end
		local placement = WPMModel.dock_placement(canon,
			{ full = full_frame, visible = visible_frame, dock = dock }, mode)
		local placement_key = string.format("%s:%s:%s:%.0f,%.0f,%.0fx%.0f", mode, placement.placement,
			placement.reason, placement.x, placement.y, placement.w, placement.h)
		if placement_key ~= _logged_placement then
			_logged_placement = placement_key
			Logger.info(LOG, "WPM widget default place: %s (%s) at %.0f,%.0f, %.0f x %.0f, %s mode%s.",
				placement.placement, placement.reason, placement.x, placement.y, placement.w, placement.h, mode,
				dock_reason and (" — Dock frame: " .. dock_reason) or "")
		end
		local scale = _scale or placement.scale
		local origin_x, origin_y
		local frame
		if _pos_x and _pos_y then
			table.insert(screens, 1, visible_frame)
			local anchor_x, anchor_y = WPMModel.clamp_anchor(canon, _pos_x, _pos_y, scale, screens)
			frame = _show_graph and WPMModel.graph_frame(canon, _wpm_history, stats, frame_opts)
				or WPMModel.compact_frame(canon, stats, frame_opts)
			frame = WPMModel.scale_frame(frame, scale)
			origin_x, origin_y = WPMModel.frame_origin(canon, frame, anchor_x, anchor_y)
		else
			-- The default place: its width as the placement narrowed it, unless the
			-- user gave a size, which keeps the placement's bottom-right.
			frame_opts.width = not _scale and placement.base_width or nil
			frame = _show_graph and WPMModel.graph_frame(canon, _wpm_history, stats, frame_opts)
				or WPMModel.compact_frame(canon, stats, frame_opts)
			frame = WPMModel.scale_frame(frame, scale)
			origin_x = placement.x + placement.w - frame.width
			origin_y = placement.y + placement.h - frame.height
		end
		-- The edit surface adds the done bar above the frame and keeps its
		-- right edge on the frame's.
		local layout = _editing and WPMModel.edit_layout(canon, frame) or nil
		_edit_layout = layout
		local offset_x, offset_y = layout and layout.frame_x or 0, layout and layout.frame_y or 0
		local canvas_width = layout and layout.width or frame.width
		local canvas_height = layout and layout.height or frame.height
		local compact_w, compact_h = WPMModel.pill_size(canon)
		compact_w, compact_h = compact_w * scale, compact_h * scale
		_drawn.origin_x, _drawn.origin_y, _drawn.scale = origin_x, origin_y, scale
		if not is_current(generation) then return false end

		-- Publish this cycle's geometry for the mouseCallback closure (see the
		-- _canvas_geom declaration in section 2 for why this indirection exists).
		_canvas_geom.canvas_width  = canvas_width
		_canvas_geom.canvas_height = canvas_height
		_canvas_geom.compact_w     = compact_w
		_canvas_geom.compact_h     = compact_h

		-- The pill's top-left is the anchor; the graph keeps its bottom-right.
		local target_x, target_y = origin_x - offset_x, origin_y - offset_y

		if not _canvas then
			local candidate = GraphicsRenderer.createWindow({
				x = target_x, y = target_y, w = canvas_width, h = canvas_height,
				clickThrough = false, alwaysOnTop = false,
			})
			if not is_current(generation) then
				if candidate and candidate ~= 0 then candidate:delete() end
				return false
			end
			if not candidate or candidate == 0 then
				Logger.error(LOG, "update_widget_body(): failed to allocate the widget canvas.")
				return false
			end
			_canvas = candidate
			_canvas:level(hs.drawing.windowLevels.cursor)
			if not is_current(generation) or _canvas ~= candidate then return false end
			_canvas:behavior({ "canJoinAllSpaces", "stationary" })
			if not is_current(generation) or _canvas ~= candidate then return false end
			local callback_canvas = _canvas
			local callback_generation = _generation
			-- Drag: mouseCallback fires on left-button down inside the canvas.
			_canvas:mouseCallback(function(c, event, id, x, y)
				-- Native canvas callbacks may already be queued when stop()/pause
				-- deletes the surface. Fence the retained closure both while PAUSED
				-- and after a later start creates a different canvas generation.
				if not _running or callback_generation ~= _generation
					or c ~= callback_canvas or _canvas ~= callback_canvas then
					return
				end
				if event == "mouseDown" then
					-- While editing, the bar's button ends the edit and the corner
					-- grip resizes; anywhere else drags, as it always has.
					local kind = _edit_layout and WPMModel.edit_hit(_edit_layout, x or -1, y or -1) or "move"
					if kind == "done" then
						clear_drag_lease()
						M.set_editing(false)
						return
					end
					_drag_start_mouse = pointer_position()
					_drag_start_frame = c:frame()
					_drag_kind = kind
					_drag_start_scale = _drawn.scale
					_drag_origin = { x = _drawn.origin_x, y = _drawn.origin_y }
				elseif event == "mouseUp" then
					local kind = _drag_kind
					clear_drag_lease()
					if kind == "resize" then
						-- The resize already moved the anchor and the size; keep both.
						M._save_placement()
						return
					end
					if kind == nil then return end
					-- Persist final compact-anchor position.
					-- Read geometry from the live _canvas_geom table, not the plain
					-- canvas_width/compact_w/compact_h locals from the update cycle
					-- that first created this canvas — those locals are frozen at
					-- creation time, while _canvas_geom is refreshed on every
					-- update_widget_body() cycle and reflects the CURRENT mode
					-- (e.g. after the user toggled graph mode post-creation).
					local f = c:frame()
					if type(f) ~= "table" or not finite_coordinate(f.x) or not finite_coordinate(f.y) then return end
					-- The canvas's bottom-right is the pill's in every mode: the graph
					-- shares it, and the edit bar sits above, right-aligned.
					local next_x = f.x + _canvas_geom.canvas_width  - _canvas_geom.compact_w
					local next_y = f.y + _canvas_geom.canvas_height - _canvas_geom.compact_h
					if not finite_coordinate(next_x) or not finite_coordinate(next_y) then return end
					_pos_x, _pos_y = next_x, next_y
					M._save_placement()
				elseif event == "mouseMove" and _drag_kind == "resize" then
					local cur = pointer_position()
					local next_scale = WPMModel.resize_scale(CONFIG.canon, _drag_start_scale,
						cur.x - _drag_start_mouse.x, cur.y - _drag_start_mouse.y)
					if not next_scale then return end
					-- The frame's top-left stays put while its size follows the grip.
					local base = _show_graph and CONFIG.canon.graph or nil
					local base_w, base_h = WPMModel.pill_size(CONFIG.canon)
					if base then base_w, base_h = base.width, base.height end
					local frame = { mode = _show_graph and "graph" or "compact", scale = next_scale,
						width = base_w * next_scale, height = base_h * next_scale }
					_scale = next_scale
					_pos_x, _pos_y = WPMModel.anchor_from_origin(CONFIG.canon, frame, _drag_origin.x, _drag_origin.y)
					update_widget(callback_generation)
				elseif event == "mouseMove" and _drag_start_mouse then
					local cur = pointer_position()
					local dx  = cur.x - _drag_start_mouse.x
					local dy  = cur.y - _drag_start_mouse.y
					c:frame({
						x = _drag_start_frame.x + dx,
						y = _drag_start_frame.y + dy,
						w = _drag_start_frame.w,
						h = _drag_start_frame.h,
					})
				end
			end)
			if not is_current(generation) or _canvas ~= candidate then return false end
			-- hs.canvas initializes every tracking flag to false and its native
			-- dispatcher delivers a callback only for an enabled class, so the
			-- callback above would never run without this explicit opt-in.
			_canvas:canvasMouseEvents(true, true, false, true)
			if not is_current(generation) or _canvas ~= candidate then return false end
		else
			-- Only reposition when not dragging: a move drag owns the frame. A
			-- resize keeps the frame's top-left and draws each new size here.
			if not _drag_start_mouse or _drag_kind == "resize" then
				_canvas:frame({ x = target_x, y = target_y, w = canvas_width, h = canvas_height })
			end
		end
		if not is_current(generation) then return false end
		local canvas = _canvas

		-- The frame the shared model computed, as hs.canvas elements, offset by
		-- the edit bar while the widget is being placed.
		local elements = {}
		local radii = { xRadius = frame.radius, yRadius = frame.radius }
		local ox, oy = offset_x, offset_y
		local whole = { x = ox, y = oy, w = frame.width, h = frame.height }
		if frame.mode == "graph" then
			table.insert(elements, { type = "rectangle", action = "fill", frame = whole,
				fillColor = { hex = frame.background, alpha = frame.background_alpha }, roundedRectRadii = radii })
			table.insert(elements, { type = "rectangle", action = "stroke", frame = whole,
				strokeColor = { hex = frame.border, alpha = frame.border_alpha },
				strokeWidth = frame.border_width, roundedRectRadii = radii })
			if #frame.points > 0 then
				local area = { { x = ox + frame.padding, y = oy + frame.bottom } }
				local line = {}
				for _, point in ipairs(frame.points) do
					area[#area + 1] = { x = ox + point.x, y = oy + point.y }
					line[#line + 1] = { x = ox + point.x, y = oy + point.y }
				end
				area[#area + 1] = { x = ox + frame.width - frame.padding, y = oy + frame.bottom }
				table.insert(elements, { type = "segments", coordinates = area, action = "fill",
					fillColor = { hex = frame.line, alpha = frame.fill_alpha } })
				table.insert(elements, { type = "segments", coordinates = line, action = "stroke",
					strokeColor = { hex = frame.line, alpha = frame.line_alpha }, strokeWidth = frame.line_width })
			end
			table.insert(elements, { type = "text", text = frame.label,
				textColor = { hex = frame.text, alpha = 1 }, textSize = frame.text_size, textAlignment = "center",
				frame = { x = ox, y = oy + frame.padding, w = frame.width, h = frame.text_size + 6 * scale } })
		else
			-- Two zones: the number over a darker strip holding the unit.
			table.insert(elements, { type = "rectangle", action = "fill", frame = whole,
				fillColor = { hex = frame.background, alpha = frame.alpha }, roundedRectRadii = radii })
			table.insert(elements, { type = "rectangle", action = "fill",
				fillColor = { hex = frame.strip, alpha = frame.alpha },
				frame = { x = ox, y = oy + frame.strip_y, w = frame.width, h = frame.height_unit } })
			table.insert(elements, { type = "text", text = frame.number,
				textColor = { hex = frame.text, alpha = frame.number_alpha },
				textSize = frame.number_font_size, textAlignment = "center",
				frame = { x = ox, y = oy, w = frame.width, h = frame.height_number } })
			table.insert(elements, { type = "text", text = frame.unit,
				textColor = { hex = frame.text, alpha = frame.unit_alpha },
				textSize = frame.unit_font_size, textAlignment = "center",
				frame = { x = ox, y = oy + frame.strip_y, w = frame.width, h = frame.height_unit } })
		end
		if layout then
			-- The edit chrome: an outline round the widget, its resize grip, and
			-- the bar above it with the done button.
			local e = WPMModel.edit_style(canon)
			table.insert(elements, { type = "rectangle", action = "stroke", frame = whole,
				strokeColor = { hex = e.outline_color, alpha = 1 }, strokeWidth = e.outline_width,
				roundedRectRadii = radii })
			local g = layout.grip
			table.insert(elements, { type = "segments", action = "fill", closed = true,
				coordinates = { { x = g.x + g.w, y = g.y }, { x = g.x + g.w, y = g.y + g.h }, { x = g.x, y = g.y + g.h } },
				fillColor = { hex = e.outline_color, alpha = 1 } })
			table.insert(elements, { type = "rectangle", action = "fill",
				frame = { x = layout.bar.x, y = layout.bar.y, w = layout.bar.w, h = layout.bar.h },
				fillColor = { hex = e.bar_background, alpha = e.bar_background_alpha },
				roundedRectRadii = { xRadius = e.button_radius, yRadius = e.button_radius } })
			local b = layout.button
			table.insert(elements, { type = "rectangle", action = "fill",
				frame = { x = b.x, y = b.y, w = b.w, h = b.h },
				fillColor = { hex = e.button_background, alpha = 1 },
				roundedRectRadii = { xRadius = e.button_radius, yRadius = e.button_radius } })
			table.insert(elements, { type = "text", text = WPMShared.edit_done_label(),
				textColor = { hex = e.text_color, alpha = 1 }, textSize = e.bar_font_size, textAlignment = "center",
				frame = { x = b.x, y = b.y + (b.h - e.bar_font_size * TEXT_LINE_EM) / 2, w = b.w,
					h = e.bar_font_size * TEXT_LINE_EM } })
		end

		canvas:replaceElements(elements)
		if not is_current(generation) or _canvas ~= canvas then return false end
		canvas:show()
		_shown_readout = math.floor(display_wpm) > 0 and WPMModel.readout_label(display_wpm, frame_opts.unit) or nil
	else
		if _canvas then _canvas:hide() end
		-- The burst ended: its speed is said once, never on a refresh that
		-- keeps the widget hidden.
		local readout = _shown_readout
		_shown_readout = nil
		if readout then SystemA11y.announce_event(readout) end
	end
end

--- Releases the exact recurring timer while retaining refused cleanup debt.
--- @return boolean settled True only when no native timer remains owned.
local function release_timer()
	if not _timer then return true end
	local handle = _timer
	local ok, settled = xpcall(function()
		return TimerScheduler.cancel(handle)
	end, debug.traceback)
	if not ok or settled ~= true then
		Logger.error(LOG, "WPM widget timer cleanup failed; exact handle retained: %s.",
			tostring(ok and settled or settled))
		return false
	end
	if _timer == handle then _timer = nil end
	return true
end

--- Releases the exact mouse eventtap while retaining refused cleanup debt.
--- @return boolean settled True only when no native eventtap remains owned.
local function release_mouse_tap()
	if not _mouse_tap then return true end
	local tap = _mouse_tap
	local ok, stopped = xpcall(function()
		if type(tap.stop) ~= "function" then error("mouse eventtap has no stop method") end
		tap:stop()
		if type(tap.isEnabled) ~= "function" then error("mouse eventtap has no state probe") end
		return tap:isEnabled()
	end, debug.traceback)
	if not ok or stopped ~= false then
		Logger.error(LOG, "WPM widget mouse eventtap cleanup failed; exact handle retained: %s.",
			tostring(ok and stopped or stopped))
		return false
	end
	if _mouse_tap == tap then _mouse_tap = nil end
	return true
end

--- Releases both runtime capabilities without hiding a sibling cleanup failure.
--- @return boolean settled True only when both exact capabilities were released.
local function release_runtime()
	local generation = _generation
	local timer_stopped = release_timer()
	if generation ~= _generation then return false end
	local tap_stopped = release_mouse_tap()
	return generation == _generation and timer_stopped and tap_stopped
end

--- Retires the exact canvas before allowing another widget generation.
--- @return boolean settled
local function release_canvas()
	if _canvas_releasing then return false end
	local canvas = _canvas
	if not canvas then return true end
	_canvas_releasing = true
	local ok = pcall(function() canvas:delete() end)
	_canvas_releasing = false
	if not ok then
		Logger.error(LOG, "WPM widget canvas cleanup failed; exact canvas retained.")
		return false
	end
	if _canvas == canvas then _canvas = nil end
	return true
end





-- =====================================
-- =====================================
-- ======= 4/ Public Control API =======
-- =====================================
-- =====================================

--- Whether an event was posted by this process.
--- @param event any The eventtap event.
--- @return boolean
local function is_own_event(event)
	local properties = hs.eventtap.event.properties
	local key = type(properties) == "table" and properties.eventSourceUnixProcessID or nil
	if key == nil or event == nil or type(hs.processInfo) ~= "table" then return false end
	local ok, pid = pcall(function() return event:getProperty(key) end)
	return ok and pid ~= nil and pid == hs.processInfo.processID
end

--- Starts the floating widget loop.
--- @param show_graph boolean Whether to draw the history curve.
--- @return boolean committed True only when both polling capabilities are active.
function M.start(show_graph)
	local want_graph = show_graph or false
	-- Idempotent: the menu tree rebuild re-invokes start() on every refresh. Skip the
	-- redundant timer restart and full canvas re-render when already running with the
	-- same graph mode — the 0.2 s timer already keeps the display fresh. Only a real
	-- graph-mode change falls through to redraw immediately.
	if _running and _show_graph == want_graph then
		_pause_restore_pending = false
		return true
	end
	if _running then
		_show_graph = want_graph
		local updated = update_widget(_generation)
		if updated then _pause_restore_pending = false end
		return updated
	end
	-- A destroyed canvas cannot deliver the mouseUp that closes its drag. Never
	-- let that lease gate positioning or move a later canvas generation.
	-- Diagnostic sinks can stop or restart this owner before acquisition begins.
	local before_start = _generation
	clear_drag_lease()
	Logger.debug(LOG, "Starting floating WPM widget…")
	if before_start ~= _generation then return false end
	if not release_runtime() then
		Logger.error(LOG, "WPM widget start refused: prior cleanup remains pending.")
		return false
	end
	if before_start ~= _generation then return false end
	if not release_canvas() then return false end
	if before_start ~= _generation then return false end
	_show_graph = want_graph
	-- A new run reads the Dock afresh: it may have moved while the widget was off.
	_dock_frame.invalidate()
	_logged_placement = nil
	_generation = _generation + 1
	local generation = _generation
	local timer_ok, timer_candidate, timer_committed = xpcall(function()
		return TimerScheduler.every(CONFIG.update_s, function()
			if not _running or generation ~= _generation then return end
			update_widget(generation)
		end)
	end, debug.traceback)
	if generation ~= _generation then
		-- A start ordered from the refusal's own log line runs by now: its timer
		-- and its generation stay, only this candidate is given back
		pcall(TimerScheduler.cancel, timer_candidate)
		return false
	end
	if type(timer_candidate) == "table" then _timer = timer_candidate end
	if not timer_ok or type(timer_candidate) ~= "table" or timer_committed ~= true then
		_generation = _generation + 1
		release_timer()
		Logger.error(LOG, "WPM widget timer acquisition failed: %s.",
			tostring((not timer_ok) and timer_candidate or timer_committed))
		return false
	end

	-- Watch all mouse/touchpad events to know when to hide the widget: any move,
	-- a single pixel included, a drag, a click or a wheel or touchpad scroll ends
	-- the typing burst (TWD-2, decided by the maintainer on 2026-11-16).
	local types = hs.eventtap.event.types
	local tap_ok, tap_candidate = xpcall(function()
		return require("keyboard.adapters.event_tap_gate").new({
			types.mouseMoved, types.leftMouseDragged, types.rightMouseDragged, types.otherMouseDragged,
			types.leftMouseDown, types.rightMouseDown, types.otherMouseDown, types.scrollWheel,
		}, function(event)
			if not _running or generation ~= _generation then return false end
			-- A move this process posted (a cursor restore, a pointer action) is no
			-- user input.
			if is_own_event(event) then return false end
			-- Even a single move immediately after a key must hide the widget.
			_last_mouse_sec = hs.timer.absoluteTime() / 1000000000
			return false  -- do not consume the event
		end)
	end, debug.traceback)
	if not tap_ok or tap_candidate == nil or tap_candidate == false then
		_generation = _generation + 1
		release_timer()
		Logger.error(LOG, "WPM widget mouse eventtap construction failed: %s.",
			tostring(tap_candidate))
		return false
	end
	_mouse_tap = tap_candidate
	local start_ok, started = xpcall(function()
		if type(tap_candidate.start) ~= "function" then error("mouse eventtap has no start method") end
		tap_candidate:start()
		if type(tap_candidate.isEnabled) ~= "function" then error("mouse eventtap has no state probe") end
		return tap_candidate:isEnabled()
	end, debug.traceback)
	if not start_ok or started ~= true then
		_generation = _generation + 1
		release_runtime()
		Logger.error(LOG, "WPM widget mouse eventtap start failed: %s.",
			tostring(start_ok and started or started))
		return false
	end
	_running = true
	local updated = update_widget(generation)
	if not is_current(generation) then return false end
	if not updated then M.stop(); return false end
	_pause_restore_pending = false
	Logger.info(LOG, "Floating WPM widget started successfully.")
	return is_current(generation)
end

--- Halts the widget and clears the screen.
--- @return boolean settled True only when both polling capabilities were released.
function M.stop()
	clear_drag_lease()
	-- An edit belongs to the running widget: stopping or pausing ends it.
	_editing = false
	_edit_layout = nil
	-- Idempotent: a menu rebuild while the widget is off re-invokes stop() repeatedly.
	-- Nothing to tear down means nothing to log — return before the start/stop banner.
	if not _running and not _timer and not _mouse_tap and not _canvas then
		-- A sink may cancel startup before it acquires its first native handle.
		_generation = _generation + 1
		return true
	end
	_running = false
	-- A stop or a pause is no burst ending: nothing is said.
	_shown_readout = nil
	_generation = _generation + 1
	local generation = _generation
	local runtime_stopped = release_runtime()
	if generation ~= _generation then return false end
	if not release_canvas() then return false end
	if generation ~= _generation then return false end
	Logger.debug(LOG, "Stopping floating WPM widget…")
	if generation ~= _generation then return false end
	if not runtime_stopped then
		Logger.error(LOG, "WPM widget stop incomplete: runtime cleanup remains pending.")
		return false
	end
	Logger.info(LOG, "Floating WPM widget stopped.")
	return generation == _generation and not _running
end

function M.is_running()
	return _running == true or _pause_restore_pending == true
end

--- Restores a floating surface with the exact graph mode it owned before pause.
--- @return boolean committed
function M.resume_after_pause()
	_pause_restore_pending = true
	return M.start(_show_graph)
end

--- Writes several settings as one change: a refused write puts back the ones
--- already made.
--- @param updates table Ordered {key, value} pairs.
--- @return boolean committed
local function store_together(updates)
	local previous = {}
	for index, update in ipairs(updates) do
		local read, before = Storage.read_exact(update[1])
		if read then previous[index] = { before } end
		if not read or Storage.set(update[1], update[2]) ~= true then
			for undo = index - 1, 1, -1 do
				local key, value = updates[undo][1], previous[undo][1]
				if value == nil then Storage.delete(key) else Storage.set(key, value) end
			end
			return false
		end
	end
	return true
end

--- Saves where the user left the pill and, once resized, its size. Both are
--- kept or neither is, so the pill never returns at a new place with an old size.
--- Exposed for the drag handlers above, which are declared before this table
--- is filled in.
function M._save_placement()
	if not _SETTINGS_X or not finite_coordinate(_pos_x) or not finite_coordinate(_pos_y) then return end
	local updates = { { _SETTINGS_X, _pos_x }, { _SETTINGS_Y, _pos_y } }
	if _scale and _SETTINGS_SCALE then updates[3] = { _SETTINGS_SCALE, _scale } end
	if not store_together(updates) then
		Logger.error(LOG, "The widget's new place could not be saved — it returns to the last one on restart.")
		return
	end
	Logger.debug(LOG, "Widget placed at %.0f,%.0f, size %s.", _pos_x, _pos_y, tostring(_scale or "default"))
end

--- Resets the widget to its default place and size: bottom-right, as tall as
--- a bottom Dock.
function M.reset_position()
	_pos_x = nil
	_pos_y = nil
	_scale = nil
	if _SETTINGS_X then
		Storage.delete(_SETTINGS_X)
		Storage.delete(_SETTINGS_Y)
	end
	if _SETTINGS_SCALE then Storage.delete(_SETTINGS_SCALE) end
	Logger.info(LOG, "Widget position and size reset to default.")
	-- Redraw at once while it is up, so the reset is seen without typing.
	if _running and _canvas and _editing then update_widget(_generation) end
end

--- Starts or ends placing the widget by hand. While editing, the widget stays
--- on screen over a simulated speed, drags and resizes; ending the edit keeps
--- the place and size and returns it to showing only while typing.
--- @param editing boolean
--- @return boolean committed True when the widget is in the asked state.
function M.set_editing(editing)
	local wanted = editing == true
	if wanted and not _running then
		Logger.error(LOG, "WPM widget edit refused: the widget is not running.")
		return false
	end
	if _editing == wanted then return true end
	_editing = wanted
	clear_drag_lease()
	if not wanted then _edit_layout = nil end
	Logger.info(LOG, wanted and "WPM widget edit started." or "WPM widget edit ended.")
	-- Redraw at once: entering shows the widget, leaving drops the edit bar.
	if _running then update_widget(_generation) end
	return _editing == wanted
end

--- @return boolean True while the widget is being placed by hand.
function M.is_editing()
	return _editing
end

--- Enables or disables source-based widget coloring.
--- @param enabled boolean Whether source colors should be active.
function M.set_use_source_colors(enabled)
	_use_source_colors = enabled ~= false
end

--- Captures the exact display policy and current native lifecycle posture.
--- @return table snapshot Detached settings, without canvas or timer handles.
function M.configuration_snapshot()
	return { running = M.is_running(), colors = _use_source_colors, graph = _show_graph }
end

--- Reconciles scope settings through the existing terminal lifecycle owner.
--- @param config table Previously captured or explicitly planned display settings.
--- @return boolean committed True only after native resources settle.
function M.apply_configuration(config)
	assert(type(config) == "table" and type(config.running) == "boolean"
		and type(config.colors) == "boolean" and type(config.graph) == "boolean", "invalid WPM scope configuration")
	M.set_use_source_colors(config.colors)
	if config.running then return M.start(config.graph) == true end
	_show_graph = config.graph
	if M.stop() ~= true then return false end
	_pause_restore_pending = false
	return M.is_running() == false
end

return M
