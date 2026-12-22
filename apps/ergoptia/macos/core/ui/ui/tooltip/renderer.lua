--- core/ui/ui/tooltip/renderer.lua

--- ==============================================================================
--- MODULE: Tooltip Renderer
--- DESCRIPTION:
--- Handles UI canvas creation and screen coordinate resolution.
---
--- FEATURES & RATIONALE:
--- 1. Pure Engine: No domain logic, handles only drawing and positioning.
--- 2. Crash Resilience: Wrapped in pcalls to prevent OS rendering locks.
--- ==============================================================================

local M = {}
local hs = hs
local Logger = require("core.logger.engine.logger")
local LOG = "tooltip_renderer"
local Config = require("core.ui.ui.tooltip.config")
local AXResponsiveness = require("onboarding.adapters.accessibility_permission")
-- The two pieces of tooltip maths that must not differ between drivers, and
-- are pinned to the same JSON vectors on both.
local SharedTint   = require("core.ui.engine.tooltip.tint")
local SystemA11y   = require("core.ui.adapters.system_accessibility")
local SharedLayout = require("core.ui.engine.tooltip.layout")
local SharedCaret  = require("core.ui.engine.tooltip.caret")
local WebAccessibility = require("core.ui.adapters.ax_web_accessibility")
local CaretObserver = require("core.ui.adapters.ax_caret_observer")
local Timings = require("core.timing.engine.timings")
local CategoryGlyph = require("hotstrings.engine.category_glyph")

-- Corner arc radius for ALL tooltip rounding (single + stacked canvases). Read
-- from the shared cross-driver source (_shared/core/ui/data/tooltip/constants.toml → Config)
-- so macOS and Windows round identically — never hardcode it here.
local CORNER_RADIUS = Config.layout.corner_radius

-- hs.canvas reads a colour's components in the calibrated (Generic RGB) space,
-- whose gamma is 1.8, where Windows and Linux draw the shared colours as sRGB
-- (gamma 2.2): the same tint shows lighter on macOS. Measured on the canvas's
-- pixels (tools/diagnostics/macos_tooltip_canvas.lua), the chip's glyph in a
-- yellow or green tint read 5.8:1 to 6.9:1 on its chip instead of the 7.36:1 or
-- more it reads on Linux.
local CALIBRATED_GAMMA = 1.8
local SRGB_GAMMA       = 2.2

--- The canvas colour that shows as the given sRGB colour.
--- @param color table { red, green, blue, alpha } or { white, alpha } in sRGB.
--- @return table The same colour, its components in the canvas's space.
function M.srgb_to_canvas(color)
	local function channel(value) return value ^ (SRGB_GAMMA / CALIBRATED_GAMMA) end
	if color.white ~= nil then return { white = channel(color.white), alpha = color.alpha } end
	return { red = channel(color.red), green = channel(color.green), blue = channel(color.blue),
		alpha = color.alpha }
end






-- ===============================
-- ===============================
-- ======= 1/ Canvas Setup =======
-- ===============================
-- ===============================

-- Canvas element index map (single source of truth — used by both render() and
-- the partial-update setters that mutate elements without re-rendering the whole
-- canvas, which is what avoids flicker during streaming).
M.ELEM_BG          = 1  -- Filled rounded background (tinted)
M.ELEM_BORDER      = 2  -- Stroked rounded border
M.ELEM_PREDS       = 3  -- Predictions block (variable zone — streamed text)
M.ELEM_SEPARATOR   = 4  -- Thin horizontal separator above hint/info
M.ELEM_HINT        = 5  -- Hint line (or hint+info combined when they fit on one row)
M.ELEM_INFO        = 6  -- Info bar (variable zone — TTFT/TTLT timing line)
M.ELEM_MODEL_INFO  = 7  -- Stable "model + prompt" header (FIXED zone — render once per chain)
M.ELEM_LABELS      = 8  -- Shortcut column, right-aligned over the predictions block

M.canvas = hs.canvas.new({ x = 0, y = 0, w = 0, h = 0 })
if M.canvas then
	M.canvas:level(hs.canvas.windowLevels.cursor)
	M.canvas:behavior(hs.canvas.windowBehaviors.canJoinAllSpaces)
	M.canvas:appendElements(
		{ type = "rectangle", action = "fill", roundedRectRadii = { xRadius = CORNER_RADIUS, yRadius = CORNER_RADIUS } },
		{ type = "rectangle", action = "strokeAndFill", fillColor = { white = 0, alpha = 0 }, strokeColor = Config.colors.border, strokeWidth = 1, roundedRectRadii = { xRadius = CORNER_RADIUS, yRadius = CORNER_RADIUS } },
		{ type = "text" },
		{ type = "rectangle" },
		{ type = "text" },
		{ type = "text" },
		{ type = "text", action = "skip" },
		{ type = "text", action = "skip" }
	)
end

--- Compares a requested canvas element value with the native value read back.
--- Styled-text userdata may be copied by the Objective-C bridge, so the native
--- identity predicate must compare both its text and rendering attributes.
--- @param expected any Requested attribute value.
--- @param observed any Native attribute value read after the write.
--- @return boolean matches Whether the native value represents the request.
local function canvas_values_match(expected, observed)
	if type(expected) ~= "userdata" and type(observed) ~= "userdata" then
		return observed == expected
	end
	if type(expected) ~= "userdata" or type(observed) ~= "userdata" then return false end
	local method_ok, identity_method = pcall(function() return expected.isIdentical end)
	if not method_ok or type(identity_method) ~= "function" then return false end
	local identity_ok, identical = pcall(identity_method, expected, observed)
	return identity_ok and identical == true
end

--- Hides one native canvas and verifies the resulting visibility state.
--- A nil canvas is already absent; a live canvas must satisfy both the native
--- return contract and the independent isShowing() observation.
--- @param canvas table|userdata|nil Canvas object to hide.
--- @param label string Diagnostic canvas label.
--- @return boolean hidden Whether no owned native surface remains shown.
local function hide_canvas_verified(canvas, label)
	if canvas == nil then return true end
	local hide_method_ok, hide_method = pcall(function() return canvas.hide end)
	if not hide_method_ok or type(hide_method) ~= "function" then
		Logger.error(LOG, "Failed to hide %s: native hide method is unavailable (%s).",
			label, tostring(hide_method))
		return false
	end
	local status_method_ok, status_method = pcall(function() return canvas.isShowing end)
	if not status_method_ok or type(status_method) ~= "function" then
		Logger.error(LOG, "Failed to hide %s: native visibility method is unavailable (%s).",
			label, tostring(status_method))
		return false
	end

	local hide_ok, hide_result = pcall(hide_method, canvas)
	if not hide_ok then
		Logger.error(LOG, "Failed to hide %s: %s.", label, tostring(hide_result))
		return false
	end
	if hide_result == nil or hide_result == false then
		Logger.error(LOG, "Failed to hide %s: invalid native result (%s).",
			label, tostring(hide_result))
		return false
	end

	local status_ok, is_showing = pcall(status_method, canvas)
	if not status_ok then
		Logger.error(LOG, "Failed to verify hidden %s: %s.", label, tostring(is_showing))
		return false
	end
	if is_showing == true then
		Logger.error(LOG, "%s remained visible after native hide.", label)
		return false
	end
	if is_showing ~= false then
		Logger.error(LOG, "Failed to verify hidden %s: invalid native status (%s).",
			label, tostring(is_showing))
		return false
	end
	return true
end

--- Shows one native canvas and verifies the resulting visibility state.
--- The Objective-C bridge documents show() as returning the canvas object, so
--- nil/false is a rejected commit even if no Lua exception escaped.  The
--- independent isShowing() read-back prevents a no-op native call from arming
--- interaction watchers for pixels that never became visible.
--- @param canvas table|userdata|nil Canvas object to show.
--- @param label string Diagnostic canvas label.
--- @return boolean shown Whether the owned native surface is observably shown.
local function show_canvas_verified(canvas, label)
	if canvas == nil then
		Logger.error(LOG, "Failed to show %s: canvas is unavailable.", label)
		return false
	end
	local show_method_ok, show_method = pcall(function() return canvas.show end)
	if not show_method_ok or type(show_method) ~= "function" then
		Logger.error(LOG, "Failed to show %s: native show method is unavailable (%s).",
			label, tostring(show_method))
		return false
	end
	local status_method_ok, status_method = pcall(function() return canvas.isShowing end)
	if not status_method_ok or type(status_method) ~= "function" then
		Logger.error(LOG, "Failed to show %s: native visibility method is unavailable (%s).",
			label, tostring(status_method))
		return false
	end

	local show_ok, show_result = pcall(show_method, canvas)
	if not show_ok then
		Logger.error(LOG, "Failed to show %s: %s.", label, tostring(show_result))
		return false
	end
	if show_result == nil or show_result == false then
		Logger.error(LOG, "Failed to show %s: invalid native result (%s).",
			label, tostring(show_result))
		return false
	end

	local status_ok, is_showing = pcall(status_method, canvas)
	if not status_ok then
		Logger.error(LOG, "Failed to verify visible %s: %s.", label, tostring(is_showing))
		return false
	end
	if is_showing == false then
		Logger.error(LOG, "%s remained hidden after native show.", label)
		return false
	end
	if is_showing ~= true then
		Logger.error(LOG, "Failed to verify visible %s: invalid native status (%s).",
			label, tostring(is_showing))
		return false
	end
	return true
end

--- Updates a single text element without redrawing the rest of the canvas.
--- Used by tooltip_llm during streaming to refresh the info bar / model header
--- without recreating the canvas — `hs.canvas` element assignment is the
--- documented anti-flicker path.
--- @param element_index integer Canvas element index (use M.ELEM_* constants).
--- @param styled_text userdata|nil Styled text to install, or nil to skip the element.
--- @return boolean updated Whether the requested native element state was observed.
function M.set_element_text(element_index, styled_text)
	local ok, committed, detail = pcall(function()
		if not M.canvas then return false, "canvas is unavailable" end
		local element = M.canvas[element_index]
		if element == nil then return false, "element is unavailable" end
		if styled_text == nil then
			element.action = "skip"
			if element.action ~= "skip" then
				return false, "action write did not commit"
			end
			return true
		end
		element.text = styled_text
		if not canvas_values_match(styled_text, element.text) then
			return false, "text write did not commit"
		end
		element.action = "fill"
		if element.action ~= "fill" then
			return false, "action write did not commit"
		end
		return true
	end)
	if not ok then
		Logger.error(LOG, "Failed to update canvas element %s: %s.",
			tostring(element_index), tostring(committed))
		return false
	end
	if committed ~= true then
		Logger.error(LOG, "Canvas element %s update did not commit: %s.",
			tostring(element_index), tostring(detail))
		return false
	end
	return true
end





-- ====================================
-- ====================================
-- ======= 2/ Anchor Resolution =======
-- ====================================
-- ====================================

--- Generates a dark background color while injecting a slight tint hue if permitted.
---
--- The maths lives in _shared/core/ui/engine/tooltip/tint.lua and is shared with Linux.
--- Keeping the hue while imposing one lightness and one saturation is what makes
--- every category recognisable AND every panel equally readable — darkening each
--- accent by a fixed amount instead produces visibly different brightnesses side
--- by side, because accents differ wildly in lightness to begin with.
--- @param requested_tint table|nil Requested RGBA color tint.
--- @return table The resolved background color object.
function M.apply_tint(requested_tint)
	-- Reduce transparency and Increase contrast ask for an opaque panel: the
	-- text then stands on its own colour, not on whatever lies behind.
	local opaque = SystemA11y.wants_opaque()
	if not Config.settings.colorization_enabled then
		if not opaque then return Config.colors.bg end
		return { white = Config.colors.bg.white, alpha = 1 }
	end

	return SharedTint.mix(requested_tint, {
		lightness  = Config.tint_config.lightness,
		saturation = Config.tint_config.saturation,
		alpha      = opaque and 1 or Config.colors.bg_alpha,
		-- An achromatic accent has no hue to keep, and inventing one produces a
		-- red panel for a grey category.
		neutral    = Config.colors.bg,
	})
end

-- Raised inside the AX cascade to stop it at the first unanswered read: each
-- one holds the main thread for the whole messaging timeout, and the cascade
-- asked up to seven (2515 ms, field run 2026-10-31)
local UNANSWERED_SENTINEL = {}

--- Reads one AX value and stops the cascade at an unanswered read.
--- @param element userdata|table AX element.
--- @param method string attributeValue or parameterizedAttributeValue.
--- @return any value
local function ax_read(element, method, ...)
	local value, err = element[method](element, ...)
	if value == nil and type(err) == "string" and err:find(AXResponsiveness.UNANSWERED_ERROR, 1, true) then
		error(UNANSWERED_SENTINEL, 0)
	end
	return value
end

-- The caret sources of the cascade, in their default order: the collapsed
-- selected range (one bounds read, plus its neighbours when it has no box),
-- then the insertion line. The field's frame comes last, as the coarse box.
local AX_CARET_LAYERS = { "selected_range", "line" }

-- The source that last located each application's caret, asked first next
-- time ([tooltip] caret_layer_memory_ms), so an application that answers only
-- the line is not asked the range first on every render.
local _caret_memory = nil

--- The per-application caret source memory, created on first use.
--- @return table
local function caret_memory()
	if _caret_memory == nil then
		_caret_memory = SharedCaret.new_memory(Timings.ms("tooltip", "caret_layer_memory_ms"),
			CaretObserver.now_ms)
	end
	return _caret_memory
end

--- One AXBoundsForRange box, or nil.
--- @param element userdata|table Focused AX element.
--- @param location number Range start.
--- @param length number Range length.
--- @return table|nil { x, y, w, h }
local function range_box(element, location, length)
	if location < 0 then return nil end
	local bounds = ax_read(element, "parameterizedAttributeValue", "AXBoundsForRange", { location = location, length = length })
	if type(bounds) ~= "table" then return nil end
	-- A caret box may come without a width: the caret's left edge is its x.
	return { x = bounds.x, y = bounds.y, w = bounds.w or 0, h = bounds.h }
end

--- The caret of the selected range. Chromium, Electron and AppKit at a line
--- end answer a zero-length range with no box or a zero-height one: the
--- previous character's right edge (unless it is a line break, whose box is on
--- the line above), else the next character's left edge, stands in.
--- @param element userdata|table Focused AX element.
--- @return table|nil anchor
local function selected_range_caret(element)
	local text_range = ax_read(element, "attributeValue", "AXSelectedTextRange")
	if type(text_range) ~= "table" or type(text_range.location) ~= "number" then return nil end
	local location = text_range.location
	local rect = SharedCaret.rect_from_boxes(range_box(element, location, 0), nil, nil)
	if not rect then
		local previous = nil
		if location > 0 then
			local before = ax_read(element, "parameterizedAttributeValue", "AXStringForRange", { location = location - 1, length = 1 })
			if type(before) == "string" and not before:find("[\r\n]") then previous = range_box(element, location - 1, 1) end
		end
		rect = SharedCaret.rect_from_boxes(nil, previous, nil)
			or SharedCaret.rect_from_boxes(nil, nil, range_box(element, location, 1))
	end
	if rect and SharedCaret.is_plausible(rect, nil, Config.layout.max_caret_height)
		and rect.h < Config.layout.max_caret_height then
		return { x = rect.x, y = rect.y, h = rect.h, type = "caret" }
	end
	return nil
end

--- The caret's insertion line, for fields whose range has no bounds at all.
--- @param element userdata|table Focused AX element.
--- @return table|nil anchor
local function insertion_line_caret(element)
	local line_number = ax_read(element, "attributeValue", "AXInsertionPointLineNumber")
	if not line_number then return nil end
	local line_range = ax_read(element, "parameterizedAttributeValue", "AXRangeForLine", line_number)
	if not line_range then return nil end
	local bounds = ax_read(element, "parameterizedAttributeValue", "AXBoundsForRange", line_range)
	if bounds and type(bounds) == "table" and bounds.x and bounds.y and bounds.h and bounds.h > 0 and bounds.h < Config.layout.max_caret_height then
		return { x = bounds.x, y = bounds.y, h = bounds.h, type = "caret" }
	end
	return nil
end

-- Applications whose caret no source located, logged once each so a tooltip
-- placed by the field's frame is never a silent coarse placement.
local _coarse_logged = {}
local _coarse_logged_count = 0

--- Logs once per application that its caret could not be located.
--- @param pid number|nil
local function note_coarse(pid)
	if pid == nil or _coarse_logged[pid] then return end
	if _coarse_logged_count >= 64 then _coarse_logged, _coarse_logged_count = {}, 0 end
	_coarse_logged[pid], _coarse_logged_count = true, _coarse_logged_count + 1
	Logger.info(LOG, "No caret source answered for PID %s; the tooltip follows the focused field's frame.", tostring(pid))
end

-- The field the last resolved caret anchor was read in, { pid, element }, nil
-- when the anchor is no caret: only a caret can be followed.
local _caret_field = nil

--- The caret anchor of one element, the source that answered last time first.
--- @param pid number|nil Application, the memory's key.
--- @param element userdata|table Focused AX element.
--- @return table|nil anchor
local function caret_of_element(pid, element)
	local memory = caret_memory()
	for _, layer in ipairs(memory.order(pid, AX_CARET_LAYERS)) do
		local anchor = layer == "selected_range" and selected_range_caret(element)
			or (layer == "line" and insertion_line_caret(element) or nil)
		if anchor then
			memory.remember(pid, layer)
			return anchor
		end
	end
	memory.forget(pid)
	return nil
end

--- Resolves the caret, line or input-box anchor through Accessibility.
--- @param pid number|nil Frontmost application's pid, the memory's key.
--- @return table|nil anchor
--- @return boolean unanswered True when the application left a read unanswered.
local function resolve_ax_anchor(pid)
	local ok, position = pcall(function()
		local ax_engine = require("hs.axuielement")
		local focused_element = ax_read(ax_engine.systemWideElement(), "attributeValue", "AXFocusedUIElement")
		if not focused_element then return nil end

		local anchor = caret_of_element(pid, focused_element)
		if anchor then
			if pid ~= nil then _caret_field = { pid = pid, element = focused_element } end
			return anchor
		end

		local container_frame = ax_read(focused_element, "attributeValue", "AXFrame")
		if container_frame and type(container_frame) == "table" and container_frame.x and container_frame.y and container_frame.w and container_frame.h then
			note_coarse(pid)
			return { x = container_frame.x + container_frame.w / 2, y = container_frame.y + container_frame.h, h = 0, type = "input_box" }
		end

		return nil
	end)
	if not ok then
		local unanswered = position == UNANSWERED_SENTINEL
			or (type(position) == "string" and position:find(AXResponsiveness.UNANSWERED_ERROR, 1, true) ~= nil)
		return nil, unanswered
	end
	return type(position) == "table" and position or nil, false
end

--- Resolves the tooltip anchor and the screen it belongs on, asking the
--- frontmost application at most one unanswered Accessibility read per render.
--- @return table|nil anchor Table containing x, y, and optionally h and type.
--- @return table screen_frame Frame of the focused window's screen or the main one.
function M.resolve_placement()
	local pid = AXResponsiveness.frontmost_pid()
	local askable = AXResponsiveness.is_askable(pid)
	local anchor, unanswered = nil, false
	_caret_field = nil
	if askable and pid ~= nil then
		-- Electron and Chromium expose their caret only once their tree is on.
		local switched = WebAccessibility.ensure(pid, AXResponsiveness.UNANSWERED_ERROR)
		unanswered = switched == "unanswered"
	end
	if askable and not unanswered then anchor, unanswered = resolve_ax_anchor(pid) end
	if unanswered and pid ~= nil then
		AXResponsiveness.mark_unanswered(pid)
		Logger.debug(LOG, "Frontmost application (PID %s) left an Accessibility read unanswered; tooltip placed without it for %d s.",
			tostring(pid), AXResponsiveness.unanswered_cooldown_sec())
	end

	-- hs.window.focusedWindow is an Accessibility read of the same application
	local window_screen = nil
	if askable and not unanswered then
		local active_window = hs.window.focusedWindow()
		if active_window then
			if anchor == nil then
				local ok_frame, window_frame = pcall(function() return active_window:frame() end)
				if ok_frame and window_frame and type(window_frame) == "table" then
					anchor = { x = window_frame.x + window_frame.w / 2, y = window_frame.y + window_frame.h - Config.layout.window_bottom_inset, h = 0, type = "window" }
				end
			end
			if type(active_window.screen) == "function" then
				pcall(function() window_screen = active_window:screen() end)
			end
		end
	end
	return anchor, (window_screen or hs.screen.mainScreen()):frame()
end

--- Resolves the best screen coordinates to display the tooltip.
--- @return table|nil Table containing x, y, and optionally h and type.
function M.resolve_anchor()
	return (M.resolve_placement())
end







-- ====================================
-- ====================================
-- ======= 3/ Dynamic Rendering =======
-- ====================================
-- ====================================

--- Resolves where the tooltip canvas goes, given an anchor and a screen frame.
---
--- Pure: the only OS-derived inputs are the two parameters, so a test can drive
--- it with the shared corpus's synthetic screenFrame. That is the whole reason
--- it exists as a function. This maths used to be inline in M.render(), so the
--- corpus test replayed a CLONE of it defined inside the test file — while its
--- docstring claimed to catch "any divergence in clamping or positioning". It
--- pinned the clone; a divergence here was caught by nothing.
---
--- Mirrors _shared/core/ui/data/tooltip/layout.js resolvePosition + clampToScreen,
--- and the Windows _TooltipClampRect.
--- @param anchor table|nil { type = "caret"|…, x, y, w, h }; nil = screen centre-bottom.
--- @param canvas table { w, h } The canvas size in layout units.
--- @param screen_frame table { x, y, w, h } The frame to place and clamp within.
--- @return table { x, y } The clamped top-left corner.
function M.compute_position(anchor, canvas, screen_frame)
	return SharedLayout.compute_position(anchor, canvas, screen_frame, {
		caret_offset_x  = Config.layout.caret_offset_x,
		caret_offset_y  = Config.layout.caret_offset_y,
		window_offset_y = Config.layout.window_offset_y,
		screen_margin   = Config.layout.screen_margin,
	})
end

-- llm.trigger.while_hotstring_tooltip = "both": the standard canvas goes under the
-- visible hotstring rows, so the two read as one stack.
local _stack_below_hotstring = false

--- Places the standard canvas under the hotstring rows while they are shown.
--- @param enabled boolean
function M.set_stack_below_hotstring(enabled)
	_stack_below_hotstring = enabled == true
end

--- Where a canvas goes to continue the hotstring stack: under it, or above it
--- when the screen ends first, left-aligned with it and kept on screen. Pure.
--- @param stacked table { x, y, w, h } The hotstring canvas frame.
--- @param canvas table { w, h } The canvas size.
--- @param screen_frame table { x, y, w, h }
--- @return table { x, y }
function M.position_below_stack(stacked, canvas, screen_frame)
	local margin = Config.layout.screen_margin
	local gap = Config.layout.line_spacing
	local y = stacked.y + stacked.h + gap
	if y + canvas.h > screen_frame.y + screen_frame.h - margin then
		y = stacked.y - canvas.h - gap
	end
	local x = math.max(screen_frame.x + margin,
		math.min(stacked.x, screen_frame.x + screen_frame.w - canvas.w - margin))
	y = math.max(screen_frame.y + margin, math.min(y, screen_frame.y + screen_frame.h - canvas.h - margin))
	return { x = x, y = y }
end

-- What each canvas on screen was placed with, { size, screen }, so following the
-- caret moves it without measuring or asking for the screen again.
local _placed = { standard = nil, stacked = nil }

--- Moves one canvas on screen, without redrawing it.
--- @param canvas userdata|table
--- @param position table { x, y }
--- @return boolean moved
local function move_canvas(canvas, position)
	local ok, err = pcall(function() canvas:topLeft({ x = position.x, y = position.y }) end)
	if not ok then Logger.error(LOG, "The tooltip could not follow the caret: %s.", tostring(err)) end
	return ok
end

--- Moves the tooltip on screen to the caret of the field it was drawn for.
--- Called by the caret observer from a timer, never by a key. An unanswered
--- read ends the watch, as it ends a render's cascade.
--- @param pid number
--- @param element userdata|table
--- @return boolean moved
function M.follow_caret(pid, element)
	if not _placed.standard and not _placed.stacked then return false end
	if AXResponsiveness.frontmost_pid() ~= pid or not AXResponsiveness.is_askable(pid) then return false end
	local ok, anchor = pcall(caret_of_element, pid, element)
	if not ok then
		if anchor == UNANSWERED_SENTINEL then
			AXResponsiveness.mark_unanswered(pid)
			CaretObserver.stop()
		else
			Logger.error(LOG, "The moved caret could not be read: %s.", tostring(anchor))
		end
		return false
	end
	if not anchor then return false end
	local moved = false
	local stacked, standard = _placed.stacked, _placed.standard
	local below = nil
	if stacked and M.stacked_canvas then
		local at = M.compute_position(anchor, stacked.size, stacked.screen)
		moved = move_canvas(M.stacked_canvas, at)
		if standard and standard.below_stack then
			below = { x = at.x, y = at.y, w = stacked.size.w, h = stacked.size.h }
		end
	end
	if standard and M.canvas then
		moved = move_canvas(M.canvas, below
			and M.position_below_stack(below, standard.size, standard.screen)
			or M.compute_position(anchor, standard.size, standard.screen)) or moved
	end
	return moved
end

--- Records a canvas now on screen and follows the caret it was placed at.
--- @param name string "standard" or "stacked".
--- @param size table { w, h }
--- @param screen table { x, y, w, h }
--- @param below_stack boolean|nil Whether it continues the hotstring rows.
local function note_placed(name, size, screen, below_stack)
	_placed[name] = { size = size, screen = screen, below_stack = below_stack == true }
	if _caret_field then
		CaretObserver.watch(_caret_field.pid, _caret_field.element, M.follow_caret)
	end
end

--- Records that a canvas left the screen.
--- @param name string "standard" or "stacked".
local function note_removed(name)
	_placed[name] = nil
	if not _placed.standard and not _placed.stacked then CaretObserver.idle() end
end

--- The visible hotstring canvas frame the standard canvas continues, or nil.
--- @return table|nil
local function visible_stack_frame()
	if not _stack_below_hotstring or not M.stacked_canvas then return nil end
	local ok, frame = pcall(function()
		return M.stacked_canvas:isShowing() and M.stacked_canvas:frame() or nil
	end)
	return ok and type(frame) == "table" and frame or nil
end

--- Compiles the component blocks, applies layout logic, and draws the canvas.
--- The plain text of a prediction tooltip, for VoiceOver.
--- @param blocks table|userdata The payloads render() receives.
--- @return string|nil
function M.announcement_for_blocks(blocks)
	local preds = type(blocks) == "userdata" and blocks or (type(blocks) == "table" and blocks.preds or nil)
	if type(preds) == "string" then return preds end
	if preds == nil then return nil end
	local ok, text = pcall(function() return preds:getString() end)
	if ok and type(text) == "string" then return text end
	return nil
end

--- The plain text of a hotstring stack, for VoiceOver: the rows that will be
--- sent, each with its trigger, never the struck-through alternatives.
--- @param rows table The rows render_stacked() receives.
--- @return string|nil
function M.announcement_for_stacked(rows)
	local parts = {}
	for _, row in ipairs(type(rows) == "table" and rows or {}) do
		if type(row) == "table" and type(row.text) == "string" and row.text ~= "" and not row.dimmed then
			local label = type(row.trigger_label) == "string" and row.trigger_label ~= "" and (" " .. row.trigger_label) or ""
			-- The glyph is a shape a screen reader cannot describe usefully: it is
			-- named by its category instead, and only when the row shows one. The
			-- name comes first, as the badge comes first in the row.
			local category = ""
			if type(row.glyph) == "string" and row.glyph ~= "" and type(row.glyph_name_key) == "string" then
				category = require("core.i18n.engine.i18n").get(row.glyph_name_key) .. ", "
			end
			parts[#parts + 1] = category .. row.text .. label
		end
	end
	if #parts == 0 then return nil end
	return table.concat(parts, "; ")
end

--- @param blocks table|userdata The text payloads to draw.
--- @param state table The orchestrator state object.
--- @param start_watchers_callback function Function to execute event watchers post-render.
--- @return boolean rendered Whether the canvas became natively visible and the callback completed.
function M.render(blocks, state, start_watchers_callback)
	if not M.canvas or (type(blocks) ~= "table" and type(blocks) ~= "userdata") then
		Logger.error(LOG, "Cannot render tooltip: canvas or content is unavailable.")
		return false
	end
	local ok, rendered_or_err = xpcall(function()

		local size_predictions = { w = 0, h = 0 }
		if type(blocks) == "userdata" then
			size_predictions = M.canvas:minimumTextSize(3, blocks)
			blocks = { preds = blocks }
		else
			size_predictions = M.canvas:minimumTextSize(3, blocks.preds)
		end

		local hint_styled = blocks.hint_st
		local info_styled = blocks.info_st
		local space_divider = blocks.SP or Config.llm_ui.footer_space_divider
		local combined_sep  = Config.llm_ui.footer_combined_sep

		local size_hint = hint_styled and M.canvas:minimumTextSize(3, hint_styled) or { w = 0, h = 0 }
		local size_info = info_styled and M.canvas:minimumTextSize(3, info_styled) or { w = 0, h = 0 }

		local max_width = state.fixed_width or size_predictions.w
		local is_combined_layout = false
		local combined_styled = nil
		-- Hoisted out of the layout decision below so the draw site can reuse it.
		-- minimumTextSize is an ObjC text-layout call; the footer text and its
		-- metrics do not change between the two points, so measuring twice simply
		-- doubled the cost of every combined-layout render.
		local size_combined = nil

		if info_styled and hint_styled then
			local separator_styled = hs.styledtext.new(space_divider .. combined_sep .. space_divider, { font = { name = Config.fonts.main, size = Config.sizes.hint }, color = Config.colors.sep })
			combined_styled = hs.styledtext.new("") .. hint_styled .. separator_styled .. info_styled
			combined_styled = combined_styled:setStyle({ paragraphStyle = { alignment = "center" } }, 1, #combined_styled)

			size_combined = M.canvas:minimumTextSize(3, combined_styled)
			if size_combined.w <= max_width then
				is_combined_layout = true
			end
		end

		M.canvas[1].fillColor = M.apply_tint(state.bg_color)

		local canvas_width = max_width + Config.layout.pad_x * 2
		local current_y = Config.layout.pad_y

		M.canvas[3].text  = blocks.preds
		M.canvas[3].frame = { x = Config.layout.pad_x, y = current_y, w = blocks.line_limit or max_width, h = size_predictions.h }
		-- The column gets the block's whole frame, so it ends on the inner edge
		-- of the panel however far a footer widened it past the lines.
		if blocks.labels_st then
			M.canvas[M.ELEM_LABELS].text   = blocks.labels_st
			M.canvas[M.ELEM_LABELS].frame  = { x = Config.layout.pad_x, y = current_y, w = max_width, h = size_predictions.h }
			M.canvas[M.ELEM_LABELS].action = "fill"
		else
			M.canvas[M.ELEM_LABELS].action = "skip"
		end
		current_y = current_y + size_predictions.h + Config.layout.line_spacing

		if hint_styled or info_styled then
			M.canvas[4].action    = "fill"
			M.canvas[4].fillColor = Config.colors.sep
			M.canvas[4].frame     = { x = 0, y = current_y, w = canvas_width, h = 1 }
			current_y = current_y + Config.layout.line_spacing
		else
			M.canvas[4].action = "skip"
		end

		if is_combined_layout then
			M.canvas[5].action = "fill"
			M.canvas[5].text   = combined_styled
			M.canvas[5].frame  = { x = 0, y = current_y, w = canvas_width, h = size_combined.h }
			current_y = current_y + size_combined.h + Config.layout.line_spacing
			M.canvas[6].action = "skip"
		else
			if hint_styled then
				M.canvas[5].action = "fill"
				M.canvas[5].text   = hint_styled
				M.canvas[5].frame  = { x = 0, y = current_y, w = canvas_width, h = size_hint.h }
				current_y = current_y + size_hint.h + (info_styled and Config.layout.hint_spacing or Config.layout.line_spacing)
			else
				M.canvas[5].action = "skip"
			end

			if info_styled then
				M.canvas[6].action = "fill"
				M.canvas[6].text   = info_styled
				M.canvas[6].frame  = { x = 0, y = current_y, w = canvas_width, h = size_info.h }
				current_y = current_y + size_info.h + Config.layout.line_spacing
			else
				M.canvas[6].action = "skip"
			end
		end

		local canvas_height = current_y - Config.layout.line_spacing + Config.layout.pad_y
		local anchor, screen_frame = M.resolve_placement()

		local stack_frame = visible_stack_frame()
		local placed = stack_frame
			and M.position_below_stack(stack_frame, { w = canvas_width, h = canvas_height }, screen_frame)
			or M.compute_position(anchor, { w = canvas_width, h = canvas_height }, screen_frame)
		local pos_x, pos_y = placed.x, placed.y

		M.canvas:frame({ x = pos_x, y = pos_y, w = canvas_width, h = canvas_height })
		M.canvas[2].frame = { x = 0, y = 0, w = canvas_width, h = canvas_height }
		if not show_canvas_verified(M.canvas, "tooltip canvas") then return false end
		note_placed("standard", { w = canvas_width, h = canvas_height }, screen_frame, stack_frame ~= nil)
		-- A canvas is invisible to VoiceOver: the prediction is spoken when it runs.
		M.announce(M.announcement_for_blocks(blocks))

		if type(start_watchers_callback) == "function" then start_watchers_callback() end
		return true
	end, debug.traceback)

	if not ok then
		Logger.error(LOG, "Crash during UI rendering: " .. tostring(rendered_or_err) .. ".")
		M.hide()
		return false
	end
	if rendered_or_err ~= true then
		M.hide()
		return false
	end
	return true
end

--- Hands a preview or a finished prediction to VoiceOver, unless the menu's
--- hotstrings.preview_announcements switch is off (2026-11-21): VoiceOver
--- itself then says nothing of the previews, as on Windows and Linux.
--- @param text string|nil
--- @return boolean announced
function M.announce(text)
	if not Config.settings.announcements_enabled then return false end
	return SystemA11y.announce(text)
end

--- Safely hides the canvas. Also clears the stable model-info zone so the
--- next session starts with no stale header from a previous chain.
--- @return boolean hidden Whether the canvas and stable zone reached hidden state.
function M.hide()
	SystemA11y.forget_announcement()
	note_removed("standard")
	if M.canvas == nil then return true end
	local hidden = hide_canvas_verified(M.canvas, "tooltip canvas")
	local model_info_cleared = M.set_element_text(M.ELEM_MODEL_INFO, nil)
	return hidden and model_info_cleared
end





-- ============================================
-- ============================================
-- ======= 4/ Stacked hotstring tooltip =======
-- ============================================
-- ============================================

-- Reusable stacked canvas (separate from the LLM canvas so the two never
-- interfere). Created lazily on first render_stacked() call.
M.stacked_canvas = nil

-- Builds the canvas element descriptors for a `row_count`-row stacked tooltip.
-- Pure (no canvas side effects) so the structure is unit-testable even though the
-- stub hs.canvas is a no-op mock.
--
-- Each row owns its own background, so multi-row stacks carry per-row category
-- colors with NO bleed. Only the four OUTER box corners are rounded; every edge
-- between rows is a straight line. hs.canvas cannot round individual corners
-- (roundedRectRadii rounds all four) and its action="clip" is NOT honored on
-- every build (it falls back to a solid red fill — a catastrophic all-red
-- tooltip), so rounding is built WITHOUT clipping:
--   * a single-row stack is one rounded rectangle (all four corners are box
--     corners);
--   * the FIRST row draws a rounded base then a same-color square "cap" over its
--     bottom corner band, flattening the inner (separator-side) corners while the
--     top corners stay rounded;
--   * the LAST row does the mirror (rounded base, square cap over its top band);
--   * MIDDLE rows are plain squares.
-- Because each cap is the SAME color as its row, flattening a corner can never
-- reveal a different color — the bug that an earlier single-panel attempt hit.
--
-- Element layout (1-based), a uniform block of ROW_SLOTS per row:
--   row i: base = (i-1)*6+1  : [base]   row background base (rounded or square)
--                              [base+1] corner-flattening cap (skipped if unused)
--                              [base+2] category glyph chip fill (skipped without a glyph)
--                              [base+3] category glyph styled text (skipped without a glyph)
--                              [base+4] output styled text
--                              [base+5] trigger label styled text
--   separators               : sep_base = row_count*6 + 1, one rectangle per gap
--   border                   : last element = row_count*7, rounded stroke
-- The badge slots come before the output: the glyph is the row's first cell, at
-- its far left, in a filled chip so it reads as an annotation and not as typed text.
M.ROW_SLOTS = 6
function M._build_stacked_elements(row_count)
	local elements = {}
	for _ = 1, row_count do
		-- Background base + same-color corner cap, the glyph badge's frame and
		-- glyph, then the two text slots. The cap and the badge start skipped
		-- (middle rows and single-row stacks never need a cap; a row without a
		-- glyph never draws a badge).
		elements[#elements + 1] = { type = "rectangle", action = "fill" }
		elements[#elements + 1] = { type = "rectangle", action = "skip" }
		elements[#elements + 1] = { type = "rectangle", action = "skip", fillColor = { white = 0, alpha = 0 } }
		elements[#elements + 1] = { type = "text", action = "skip" }
		elements[#elements + 1] = { type = "text", action = "fill" }
		elements[#elements + 1] = { type = "text", action = "fill" }
	end
	for _ = 1, row_count - 1 do
		elements[#elements + 1] = { type = "rectangle", action = "fill" }
	end
	-- Border: strokeAndFill with transparent fill so only the rounded stroke shows.
	elements[#elements + 1] = {
		type = "rectangle", action = "strokeAndFill",
		fillColor = { white = 0, alpha = 0 },
		strokeColor = Config.colors.border,
		strokeWidth = 1,
		roundedRectRadii = { xRadius = CORNER_RADIUS, yRadius = CORNER_RADIUS },
	}
	return elements
end

--- Decides how row `i` (1-based) of a `row_count`-row stack rounds. Only the four
--- OUTER box corners round; a row's inner (separator-side) corners are flattened
--- by a same-color cap so the edges between rows stay straight. Pure so the corner
--- logic is unit-testable without a real canvas.
--- @param i integer 1-based row index.
--- @param row_count integer Total number of rows.
--- @return table { rounded = boolean, cap = "none"|"top"|"bottom" }.
function M._row_corner_plan(i, row_count)
	local is_first = (i == 1)
	local is_last  = (i == row_count)
	if is_first and is_last then
		-- Single-row stack: the row IS the box, so all four corners are box corners.
		return { rounded = true, cap = "none" }
	elseif is_first then
		-- Top row: round the top (box) corners, flatten the bottom (separator) corners.
		return { rounded = true, cap = "bottom" }
	elseif is_last then
		-- Bottom row: round the bottom (box) corners, flatten the top (separator) corners.
		return { rounded = true, cap = "top" }
	end
	-- Middle row: fully square — every corner abuts a separator.
	return { rounded = false, cap = "none" }
end

-- Build the stacked canvas once, then give it the element count of each stack.
-- A different row count replaces the elements of the same canvas: deleting and
-- recreating it rebuilt a native window whenever a typed character added or
-- dropped a row, as Windows did before it redrew its preview in place.
local function _ensure_stacked_canvas(row_count)
	local elements = M._build_stacked_elements(row_count)
	local needed = #elements
	if M.stacked_canvas and #M.stacked_canvas ~= needed then
		M.stacked_canvas:replaceElements(elements)
		if #M.stacked_canvas ~= needed then
			Logger.error(LOG, "Stacked canvas kept %d elements instead of %d.", #M.stacked_canvas, needed)
			return false
		end
	end
	if not M.stacked_canvas then
		M.stacked_canvas = hs.canvas.new({ x = 0, y = 0, w = 0, h = 0 })
		if not M.stacked_canvas then return false end
		M.stacked_canvas:level(hs.canvas.windowLevels.cursor)
		M.stacked_canvas:behavior(hs.canvas.windowBehaviors.canJoinAllSpaces)
		M.stacked_canvas:appendElements(table.unpack(elements))
	end
	return true
end

-- Memoized text measurement. canvas:minimumTextSize() is an ObjC text-layout
-- call and is the dominant per-keystroke cost of the hotstring preview — it runs
-- once per row PLUS once per trigger label on EVERY keystroke a preview is shown.
-- The measured size depends only on the string and font size (the dimmed-row
-- strikethrough does not change metrics), so cache by "<size_tag>\0<text>". The
-- two trigger labels ("★" / "↵") are measured on every render and now hit the
-- cache permanently; recurring previewed words hit it across re-renders. Bounded
-- so a long session of distinct previewed words cannot grow it without limit.
local _text_size_cache   = {}
local _text_size_cache_n = 0
local TEXT_SIZE_CACHE_MAX = 4096

--- Measures styled text via the canvas, caching the result by size_tag + text.
--- @param canvas userdata The hs.canvas used for measurement.
--- @param index integer Element index passed to minimumTextSize.
--- @param text string The raw string to measure.
--- @param size_tag string Distinguishes font sizes ("main" vs "hint").
--- @param style table The styledtext style table (used only on a cache miss).
--- @return table { w, h } size table (a private copy; safe to keep).
local function measure_styled(canvas, index, text, size_tag, style)
	local key    = size_tag .. "\0" .. text
	local cached  = _text_size_cache[key]
	if cached then return cached end
	local sz  = canvas:minimumTextSize(index, hs.styledtext.new(text, style))
	local out = { w = sz.w, h = sz.h }
	if _text_size_cache_n >= TEXT_SIZE_CACHE_MAX then
		_text_size_cache   = {}
		_text_size_cache_n = 0
	end
	_text_size_cache[key] = out
	_text_size_cache_n    = _text_size_cache_n + 1
	return out
end

-- Exposed for the memoization regression test (the stub canvas is a no-op mock,
-- so the cache behaviour is what is verifiable rather than the pixel sizes).
M._measure_styled = measure_styled

--- Whether a stacked row shows a category glyph.
--- @param row table
--- @return boolean
local function has_glyph(row)
	return type(row.glyph) == "string" and row.glyph ~= ""
end

--- Renders a stack of hotstring rows into a single canvas.
--- Each row is { text: string, tint: table|nil, trigger_label: string|nil,
--- glyph: string|nil }. The category glyph is the row's first cell, at its far
--- left in a filled chip (CategoryGlyph.badge_geometry) in the shared
--- glyph_badge grey; the output follows it and the trigger label stays alone
--- at the right. A stack without a glyph draws no badge and leaves no gap.
--- @param rows table Array of row descriptors.
--- @param state table Must contain fixed_width (or nil) and timeout_sec.
--- @param start_watchers_callback function|nil Called after canvas is shown.
--- @return boolean rendered Whether the canvas became natively visible and the callback completed.
function M.render_stacked(rows, state, start_watchers_callback)
	if not rows or #rows == 0 then
		Logger.error(LOG, "Cannot render stacked tooltip: rows are unavailable.")
		return false
	end
	local ok, rendered_or_err = xpcall(function()
		if not _ensure_stacked_canvas(#rows) then
			Logger.error(LOG, "Cannot render stacked tooltip: canvas is unavailable.")
			return false
		end

		local pad_x     = Config.layout.pad_x
		local pad_y     = Config.layout.pad_y
		local label_gap = 16   -- gap between output text and trigger label
		local row_count = #rows

		-- Measure all rows to compute common width.
		local temp_canvas = M.stacked_canvas
		local max_text_w   = 0
		local max_label_w  = 0
		local row_heights  = {}
		local label_heights = {}
		local max_glyph_w  = 0
		local max_glyph_h  = 0

		-- Dimmed (non-firing) alternative rows use a gray, strikethrough style so
		-- the user can still read them but understands they will NOT be sent.
		-- 1 = NSUnderlineStyleSingle. strikethroughColor is omitted so the line
		-- inherits the foreground color, keeping the visual cue compact.
		local DIM_COLOR = { white = 0.55, alpha = 1 }

		local function build_text_style(dimmed)
			if dimmed then
				return {
					font               = { name = Config.fonts.main, size = Config.sizes.main },
					color              = DIM_COLOR,
					strikethroughStyle = 1,
				}
			end
			return {
				font  = { name = Config.fonts.main, size = Config.sizes.main },
				color = { white = 1, alpha = 1 },
			}
		end

		for _, row in ipairs(rows) do
			local sz = measure_styled(temp_canvas, 2, row.text, "main", build_text_style(row.dimmed))
			if sz.w > max_text_w then max_text_w = sz.w end
			table.insert(row_heights, sz.h)
			if has_glyph(row) then
				local gsz = measure_styled(temp_canvas, 2, row.glyph, "hint", {
					font  = { name = Config.fonts.main, size = Config.sizes.hint },
					color = Config.colors.glyph_badge,
				})
				if gsz.w > max_glyph_w then max_glyph_w = gsz.w end
				if gsz.h > max_glyph_h then max_glyph_h = gsz.h end
			end
			if row.trigger_label and row.trigger_label ~= "" then
				local lsz = measure_styled(temp_canvas, 2, row.trigger_label, "hint", {
					font  = { name = Config.fonts.main, size = Config.sizes.hint },
					color = { white = 0.45, alpha = 1 },
				})
				if lsz.w > max_label_w then max_label_w = lsz.w end
				table.insert(label_heights, lsz.h)
			else
				table.insert(label_heights, 0)
			end
		end

		local label_zone = max_label_w > 0 and (label_gap + max_label_w) or 0
		-- One badge column for the stack; zero wide when no row shows a glyph.
		local badge = CategoryGlyph.badge_geometry(max_glyph_w, max_glyph_h, Config.layout)
		local text_x = pad_x + badge.zone
		local canvas_width  = text_x + max_text_w + label_zone + pad_x
		local total_height  = 0
		local row_top_y     = {}
		local content_h     = {}
		for i, rh in ipairs(row_heights) do
			content_h[i] = has_glyph(rows[i]) and math.max(rh, badge.h) or rh
			row_top_y[i] = total_height
			total_height = total_height + pad_y + content_h[i] + pad_y
			if i < row_count then
				total_height = total_height + 1   -- 1 px separator
			end
		end

		-- Resolve position (same anchor cascade as render()).
		local anchor, screen_frame = M.resolve_placement()

		-- The shared placement, as render(): this copy of it had missed the flip
		-- above the caret's line and covered the text at the bottom of a screen.
		local placed = M.compute_position(anchor, { w = canvas_width, h = total_height }, screen_frame)
		local pos_x, pos_y = placed.x, placed.y

		M.stacked_canvas:frame({ x = pos_x, y = pos_y, w = canvas_width, h = total_height })

		local round_radii = { xRadius = CORNER_RADIUS, yRadius = CORNER_RADIUS }

		-- Fill in per-row elements (uniform 4-slot block per row).
		for i, row in ipairs(rows) do
			local base   = (i - 1) * M.ROW_SLOTS + 1
			local top_y  = row_top_y[i]
			local row_h  = content_h[i] + pad_y * 2
			local text_y = top_y + pad_y + math.floor((content_h[i] - row_heights[i]) / 2)
			local col    = M.apply_tint(row.tint)
			local plan   = M._row_corner_plan(i, row_count)

			-- Background base. Only the outer box corners round (plan.rounded); middle
			-- rows are square. The same-color cap below flattens the inner corners the
			-- rounded base would otherwise carry into a separator.
			M.stacked_canvas[base].action    = "fill"
			M.stacked_canvas[base].frame     = { x = 0, y = top_y, w = canvas_width, h = row_h }
			M.stacked_canvas[base].fillColor = col
			M.stacked_canvas[base].roundedRectRadii = plan.rounded and round_radii or nil

			-- Corner-flattening cap (same color as the row): a band over the bottom or
			-- top CORNER_RADIUS that squares off the inner corners. Same color as the
			-- row, so flattening can never reveal a different color.
			local cap = M.stacked_canvas[base + 1]
			if plan.cap == "bottom" then
				cap.action    = "fill"
				cap.fillColor = col
				cap.frame     = { x = 0, y = top_y + row_h - CORNER_RADIUS,
					w = canvas_width, h = CORNER_RADIUS }
			elseif plan.cap == "top" then
				cap.action    = "fill"
				cap.fillColor = col
				cap.frame     = { x = 0, y = top_y, w = canvas_width, h = CORNER_RADIUS }
			else
				cap.action = "skip"
			end

			-- The category glyph chip, the row's first cell: a square fill in the
			-- chip grey, dimmed with the row like its label, and the glyph centred
			-- on it in the row's own tint (knocked out), as on Windows and Linux.
			local frame_el, glyph_el = M.stacked_canvas[base + 2], M.stacked_canvas[base + 3]
			if has_glyph(row) and badge.w > 0 then
				local pad = Config.layout.glyph_badge_pad_y
				local badge_y = top_y + pad_y + math.floor((content_h[i] - badge.h) / 2)
				frame_el.action      = "fill"
				frame_el.fillColor   = row.dimmed
					and { white = Config.colors.glyph_badge.white, alpha = 0.55 } or Config.colors.glyph_badge
				frame_el.roundedRectRadii = nil
				frame_el.frame       = { x = pad_x, y = badge_y, w = badge.w, h = badge.h }
				glyph_el.action = "fill"
				-- Filled and outlined, as on Linux: the system font may draw ✎ with
				-- strokes thinner than a pixel at the hint size, which read at 4.8:1
				-- on its chip there. AppKit takes the stroke in percent of the font
				-- size, negative to fill as well. The ink is the row's tint as Windows
				-- and Linux show it (srgb_to_canvas); the chip, shown lighter than its
				-- grey, only gains contrast from the canvas's space.
				local ink = M.srgb_to_canvas(col)
				glyph_el.text   = hs.styledtext.new(row.glyph, {
					font  = { name = Config.fonts.main, size = Config.sizes.hint },
					color = ink,
					strokeColor = ink,
					strokeWidth = -100 * Config.layout.glyph_outline / Config.sizes.hint,
					paragraphStyle = { alignment = "center" },
				})
				glyph_el.frame  = { x = pad_x, y = badge_y + pad, w = badge.w, h = badge.h - 2 * pad }
			else
				frame_el.action = "skip"
				glyph_el.action = "skip"
			end

			-- Output text (gray + strikethrough when row.dimmed; see build_text_style).
			local styled_text = hs.styledtext.new(row.text, build_text_style(row.dimmed))
			M.stacked_canvas[base + 4].text  = styled_text
			M.stacked_canvas[base + 4].frame = { x = text_x, y = text_y,
				w = max_text_w, h = row_heights[i] }

			-- Trigger label (dim, smaller font, right-aligned in label zone).
			-- Vertically centred relative to the main text row height.
			-- The label is pulled further down (alpha 0.25 vs 0.45) on dimmed
			-- rows so the whole row reads as "disabled" together.
			if row.trigger_label and row.trigger_label ~= "" and label_zone > 0 then
				local label_x      = text_x + max_text_w + label_gap
				local label_h      = label_heights[i] > 0 and label_heights[i] or row_heights[i]
				local label_offset = math.floor((row_heights[i] - label_h) / 2)
				local label_color  = row.dimmed and { white = 0.45, alpha = 0.55 }
					or { white = 0.45, alpha = 1 }
				M.stacked_canvas[base + 5].action = "fill"
				M.stacked_canvas[base + 5].text   = hs.styledtext.new(row.trigger_label, {
					font  = { name = Config.fonts.main, size = Config.sizes.hint },
					color = label_color,
				})
				M.stacked_canvas[base + 5].frame = { x = label_x,
					y = text_y + label_offset,
					w = max_label_w, h = label_h }
			else
				M.stacked_canvas[base + 5].action = "skip"
			end
		end

		-- Separators between rows: a straight 1 px line in each gap.
		local sep_base = row_count * M.ROW_SLOTS + 1
		for i = 1, row_count - 1 do
			local sep_y = row_top_y[i] + content_h[i] + pad_y * 2
			M.stacked_canvas[sep_base + i - 1].frame     = { x = 0, y = sep_y, w = canvas_width, h = 1 }
			M.stacked_canvas[sep_base + i - 1].fillColor = Config.colors.sep
			M.stacked_canvas[sep_base + i - 1].action    = "fill"
		end

		-- Rounded border on top (last element): rows + separators + border.
		local border_idx = row_count * (M.ROW_SLOTS + 1)
		M.stacked_canvas[border_idx].frame = { x = 0, y = 0, w = canvas_width, h = total_height }

		if not show_canvas_verified(M.stacked_canvas, "stacked tooltip canvas") then return false end
		note_placed("stacked", { w = canvas_width, h = total_height }, screen_frame)
		-- A canvas is invisible to VoiceOver: the preview is spoken when it runs.
		M.announce(M.announcement_for_stacked(rows))
		if type(start_watchers_callback) == "function" then start_watchers_callback() end
		return true
	end, debug.traceback)
	if not ok then
		Logger.error(LOG, "Crash during stacked tooltip rendering: " .. tostring(rendered_or_err) .. ".")
		M.hide_stacked()
		return false
	end
	if rendered_or_err ~= true then
		M.hide_stacked()
		return false
	end
	return true
end

--- Hides the stacked canvas.
--- @return boolean hidden Whether the native stacked surface reached hidden state.
function M.hide_stacked()
	SystemA11y.forget_announcement()
	note_removed("stacked")
	return hide_canvas_verified(M.stacked_canvas, "stacked tooltip canvas")
end

return M
