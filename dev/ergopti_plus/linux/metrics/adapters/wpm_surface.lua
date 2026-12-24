--- metrics/adapters/wpm_surface.lua

--- ==============================================================================
--- MODULE: WPM Widget Surface (Linux)
--- DESCRIPTION:
--- The floating typing-speed widget's window: a small undecorated GTK window,
--- always above, painted with cairo from a frame the shared model computed, and
--- dragged where the user wants it.
---
--- FEATURES & RATIONALE:
--- 1. Draws a frame, decides nothing. The pill's colours, its text, the graph's
---    curve and when to show are _shared/metrics/engine/wpm_widget_model.lua's; this file
---    only turns a frame into pixels, so macOS and Linux cannot drift apart on
---    anything but the pixels.
--- 2. Its own window. It used to call a `show_widget` the preview renderer
---    never had, and its stop() hid the preview bubble — the two surfaces share
---    nothing, and now share no window either.
--- 3. Never takes focus. A popup window, focus refused, so a click or a drag on
---    the widget cannot steal the keystroke the user is in the middle of.
--- 4. Dragged by hand. A popup window has no window manager to move it, so the
---    drag is followed here, and the place is handed back to the widget, which
---    keeps it.
--- 5. Degrades to nothing. Without lgi, GTK or a display, is_available() is
---    false and every call is a no-op.
--- 6. Named for AT-SPI. A cairo surface has no text Orca can read: while the
---    desktop's screen reader is on, the window is named by the speed it draws
---    (« 72 WPM »), as the Windows widget is, and the name is set only when it
---    changes. Nothing is spoken: the speed changes on every refresh.
--- 7. Placed by hand. While the widget is edited, the frame carries its edit
---    layout (shared model): the surface draws the done bar above the readout,
---    an outline and a corner grip, and asks the widget what a press does —
---    end the edit, resize from the grip, or drag.
--- ==============================================================================

local M = {}

local Logger = require("core.logger.engine.shim")
local SystemA11y = require("core.ui.adapters.system_accessibility")
local GuiStack = require("core.ui.engine.gui_stack")

local LOG = "metrics.adapters.wpm_surface"

-- Pango works in its own units; a pixel size is multiplied by this to get them.
local PANGO_SCALE = 1024

-- GTK_WINDOW_POPUP: no decoration, no taskbar entry, placed where it is told.
local GTK_WINDOW_POPUP = 1

-- The widget's font family. Sizes and weights are the canon's.
local FONT_FAMILY = "Sans"

-- The mouse button that drags the widget.
local PRIMARY_BUTTON = 1




-- ==============================================
-- ==============================================
-- ======= 1/ Binding ===========================
-- ==============================================
-- ==============================================

-- nil until probed; false when this machine cannot draw.
local _gtk = nil
local _window = nil
local _frame = nil
local _drag = nil
local _on_moved = nil
-- While editing: what a press at a window point does, and the grip's drag.
local _on_edit_press = nil
local _on_resize = nil
-- The name the window carries for AT-SPI, "" for none set yet.
local _accessible_name = ""

--- Binds lgi and the GTK namespaces, or records that it cannot.
--- @return table|nil
local function bind()
	if _gtk ~= nil then return _gtk or nil end
	_gtk = false
	local ok_lgi, lgi = pcall(require, "lgi")
	if not ok_lgi or type(lgi) ~= "table" then
		Logger.info(LOG, "lgi is not installed — no WPM widget on this machine.")
		return nil
	end
	local ok, bound = pcall(function()
		return {
			Gtk = lgi.require("Gtk", "3.0"),
			Gdk = lgi.require("Gdk", "3.0"),
			cairo = lgi.cairo,
			Pango = lgi.require("Pango"),
			PangoCairo = lgi.require("PangoCairo"),
			GLib = lgi.GLib,
			-- Names the window for AT-SPI; a machine without its
			-- introspection data still draws.
			Atk = (function()
				local found, atk = pcall(lgi.require, "Atk")
				return found and atk or nil
			end)(),
		}
	end)
	if ok and GuiStack.display_absent(lgi) then
		Logger.info(LOG, "GTK 3 has no display to draw on — no WPM widget.")
		return nil
	end
	if not ok or type(bound) ~= "table" then
		Logger.warn(LOG, "GTK 3 could not be bound through lgi — no WPM widget.")
		return nil
	end
	_gtk = bound
	SystemA11y.ensure_started()
	return _gtk
end

--- Test seam: forces the binding without touching a library.
--- @param value table|false|nil
function M._set_binding_for_test(value)
	_gtk = value
end

--- Whether the widget can be drawn at all.
--- @return boolean
function M.is_available()
	return bind() ~= nil
end




-- ==============================================
-- ==============================================
-- ======= 2/ Painting ==========================
-- ==============================================
-- ==============================================

--- "#rrggbb" → r, g, b in 0..1.
local function channels(hex)
	local r, g, b = tostring(hex):match("^#(%x%x)(%x%x)(%x%x)$")
	if not r then error("not a #rrggbb colour: " .. tostring(hex)) end
	return tonumber(r, 16) / 255, tonumber(g, 16) / 255, tonumber(b, 16) / 255
end

local function set_colour(cr, hex, alpha)
	local r, g, b = channels(hex)
	cr:set_source_rgba(r, g, b, alpha)
end

local function rounded_rect(cr, x, y, w, h, radius)
	local pi = math.pi
	cr:new_sub_path()
	cr:arc(x + w - radius, y + radius,     radius, -pi / 2, 0)
	cr:arc(x + w - radius, y + h - radius, radius, 0,       pi / 2)
	cr:arc(x + radius,     y + h - radius, radius, pi / 2,  pi)
	cr:arc(x + radius,     y + radius,     radius, pi,      3 * pi / 2)
	cr:close_path()
end

--- Draws `text` centred in the box (x, y, w, h), `px` pixels high.
local function centred_text(cr, g, text, px, x, y, w, h)
	local layout = g.PangoCairo.create_layout(cr)
	-- Greyscale edges: subpixel antialiasing assumes an opaque background in a
	-- known pixel order, and paints colour fringes on a translucent pill.
	local options = g.cairo.FontOptions.create()
	options:set_antialias("GRAY")
	g.PangoCairo.context_set_font_options(layout:get_context(), options)
	layout:context_changed()
	local description = g.Pango.FontDescription.from_string(FONT_FAMILY)
	description:set_absolute_size(px * PANGO_SCALE)
	layout:set_font_description(description)
	layout:set_text(text, -1)
	local _, logical = layout:get_pixel_extents()
	cr:move_to(x + (w - logical.width) / 2, y + (h - logical.height) / 2)
	g.PangoCairo.show_layout(cr, layout)
end

local function paint_compact(cr, g, f)
	rounded_rect(cr, 0, 0, f.width, f.height, f.radius)
	cr:clip()
	set_colour(cr, f.background, f.alpha)
	cr:paint()
	set_colour(cr, f.strip, f.alpha)
	cr:rectangle(0, f.strip_y, f.width, f.height_unit)
	cr:fill()
	set_colour(cr, f.text, f.number_alpha)
	centred_text(cr, g, f.number, f.number_font_size, 0, 0, f.width, f.height_number)
	set_colour(cr, f.text, f.unit_alpha)
	centred_text(cr, g, f.unit, f.unit_font_size, 0, f.strip_y, f.width, f.height_unit)
end

--- The edit chrome round a frame being placed: outline, grip, done bar.
local function paint_edit(cr, g, f)
	local e = f.edit
	local style = e.style
	cr:save()
	set_colour(cr, style.outline_color, 1)
	cr:set_line_width(style.outline_width)
	rounded_rect(cr, e.frame_x, e.frame_y, f.width, f.height, f.radius)
	cr:stroke()
	local grip = e.grip
	cr:move_to(grip.x + grip.w, grip.y)
	cr:line_to(grip.x + grip.w, grip.y + grip.h)
	cr:line_to(grip.x, grip.y + grip.h)
	cr:close_path()
	cr:fill()
	set_colour(cr, style.bar_background, style.bar_background_alpha)
	rounded_rect(cr, e.bar.x, e.bar.y, e.bar.w, e.bar.h, style.button_radius)
	cr:fill()
	set_colour(cr, style.button_background, 1)
	rounded_rect(cr, e.button.x, e.button.y, e.button.w, e.button.h, style.button_radius)
	cr:fill()
	set_colour(cr, style.text_color, 1)
	centred_text(cr, g, e.label, style.bar_font_size, e.button.x, e.button.y, e.button.w, e.button.h)
	cr:restore()
end

local function paint_graph(cr, g, f)
	rounded_rect(cr, 0, 0, f.width, f.height, f.radius)
	set_colour(cr, f.background, f.background_alpha)
	cr:fill_preserve()
	set_colour(cr, f.border, f.border_alpha)
	cr:set_line_width(f.border_width)
	cr:stroke()
	if #f.points > 0 then
		cr:move_to(f.padding, f.bottom)
		for _, point in ipairs(f.points) do cr:line_to(point.x, point.y) end
		cr:line_to(f.width - f.padding, f.bottom)
		cr:close_path()
		set_colour(cr, f.line, f.fill_alpha)
		cr:fill()
		for index, point in ipairs(f.points) do
			if index == 1 then cr:move_to(point.x, point.y) else cr:line_to(point.x, point.y) end
		end
		set_colour(cr, f.line, f.line_alpha)
		cr:set_line_width(f.line_width)
		cr:stroke()
	end
	set_colour(cr, f.text, 1)
	centred_text(cr, g, f.label, f.text_size, 0, f.padding, f.width, f.text_size + 6 * (f.scale or 1))
end

--- Paints the current frame. Exposed for the live test, which paints into an
--- image surface and reads the pixels back.
--- @param cr userdata Cairo context.
--- @param frame table From the shared model.
function M.paint(cr, frame)
	local g = bind()
	if not g then return end
	-- Transparent first, so the corners outside the rounded path show the desktop.
	cr:set_operator("SOURCE")
	cr:set_source_rgba(0, 0, 0, 0)
	cr:paint()
	cr:set_operator("OVER")
	-- An edited frame sits below the done bar, right-aligned in the window.
	cr:save()
	if frame.edit then cr:translate(frame.edit.frame_x, frame.edit.frame_y) end
	if frame.mode == "graph" then paint_graph(cr, g, frame) else paint_compact(cr, g, frame) end
	cr:restore()
	if frame.edit then paint_edit(cr, g, frame) end
end




-- ==============================================
-- ==============================================
-- ======= 3/ The window ========================
-- ==============================================
-- ==============================================

--- Calls a widget handler, logging rather than raising inside a GTK callback.
local function call_handler(fn, ...)
	if type(fn) ~= "function" then return nil end
	local ok, result = pcall(fn, ...)
	if not ok then
		Logger.error(LOG, "A widget pointer handler failed: %s.", tostring(result))
		return nil
	end
	return result
end

local function on_press(window, event)
	if event.button ~= PRIMARY_BUTTON then return false end
	-- While editing the widget says what the press does; otherwise it drags.
	local kind = (_frame and _frame.edit) and call_handler(_on_edit_press, event.x, event.y) or "move"
	if kind == "done" then return true end
	local x, y = window:get_position()
	_drag = { kind = kind == "resize" and "resize" or "move",
		mouse_x = event.x_root, mouse_y = event.y_root, x = x, y = y }
	return true
end

local function on_motion(window, event)
	if not _drag then return false end
	if _drag.kind == "resize" then
		call_handler(_on_resize, event.x_root - _drag.mouse_x, event.y_root - _drag.mouse_y, false)
		return true
	end
	window:move(math.floor(_drag.x + event.x_root - _drag.mouse_x + 0.5),
		math.floor(_drag.y + event.y_root - _drag.mouse_y + 0.5))
	return true
end

local function on_release(window, event)
	if not _drag or event.button ~= PRIMARY_BUTTON then return false end
	local drag = _drag
	_drag = nil
	if drag.kind == "resize" then
		call_handler(_on_resize, event.x_root - drag.mouse_x, event.y_root - drag.mouse_y, true)
		return true
	end
	local x, y = window:get_position()
	if type(_on_moved) == "function" then
		local ok, err = pcall(_on_moved, x, y)
		if not ok then Logger.error(LOG, "The moved-widget handler failed: %s.", tostring(err)) end
	end
	return true
end

--- Creates the window, once.
local function ensure_window()
	local g = bind()
	if not g then return nil end
	if _window then return _window end
	local window = g.Gtk.Window({ type = GTK_WINDOW_POPUP })
	window:set_app_paintable(true)
	window:set_decorated(false)
	window:set_skip_taskbar_hint(true)
	window:set_skip_pager_hint(true)
	window:set_keep_above(true)
	window:set_accept_focus(false)
	window:set_focus_on_map(false)
	local visual = window:get_screen():get_rgba_visual()
	if visual then window:set_visual(visual) end
	window:add_events(g.Gdk.EventMask.BUTTON_PRESS_MASK + g.Gdk.EventMask.BUTTON_RELEASE_MASK
		+ g.Gdk.EventMask.POINTER_MOTION_MASK)
	window.on_draw = function(_, cr)
		if _frame then
			local ok, err = pcall(M.paint, cr, _frame)
			if not ok then Logger.error(LOG, "Painting the widget failed: %s.", tostring(err)) end
		end
		return true
	end
	window.on_button_press_event = on_press
	window.on_motion_notify_event = on_motion
	window.on_button_release_event = on_release
	_window = window
	return _window
end

--- The speed a frame draws, as a screen reader says it (« 72 WPM »).
--- @param frame table From the shared model.
--- @return string|nil
function M.readout(frame)
	if type(frame.label) == "string" and frame.label ~= "" then return frame.label end
	if type(frame.number) == "string" and type(frame.unit) == "string" then return frame.number .. " " .. frame.unit end
	return nil
end

--- Names the window by the speed it draws while the screen reader is on, and
--- only when that name changes: one AT-SPI call per new speed, none per tick.
--- @param window userdata
--- @param frame table
--- @return boolean named True when a new name was set.
local function name_for_readers(window, frame)
	if not SystemA11y.settings().screen_reader then
		_accessible_name = ""
		return false
	end
	local text = M.readout(frame)
	if not text or text == _accessible_name then return false end
	local g = bind()
	if not g or not SystemA11y.name_window(window, g.Atk, nil, text) then return false end
	_accessible_name = text
	return true
end

--- Shows `frame` with its top-left corner at (x, y). A drag in progress keeps
--- the window where the user holds it.
--- @param frame table From the shared model.
--- @param x number
--- @param y number
--- @return boolean
function M.draw(frame, x, y)
	local window = ensure_window()
	if not window then return false end
	_frame = frame
	local width = frame.edit and frame.edit.width or frame.width
	local height = frame.edit and frame.edit.height or frame.height
	local called, drawn = pcall(function()
		if window:resize(width, height) == false then return false end
		if (not _drag or _drag.kind == "resize") and window:move(math.floor(x + 0.5), math.floor(y + 0.5)) == false then return false end
		name_for_readers(window, frame)
		if not window:get_visible() and window:show_all() == false then return false end
		if window:queue_draw() == false then return false end
		return window:get_visible() == true
	end)
	if not called or drawn ~= true then
		Logger.error(LOG, "The WPM window did not acknowledge its visible state.")
		return false
	end
	return true
end

--- Hides the widget and verifies the native window's terminal visibility.
--- @return boolean acknowledged
function M.hide()
	if _window then
		local called, hidden = pcall(function()
			local result = _window:hide()
			return result ~= false and _window:get_visible() == false
		end)
		if not called or hidden ~= true then
			Logger.error(LOG, "The WPM window did not acknowledge its hidden state.")
			return false
		end
	end
	_drag = nil
	return true
end

--- @return boolean
function M.is_visible()
	if not _window then return false end
	local ok, visible = pcall(function() return _window:get_visible() end)
	return ok and visible == true
end

--- The window's top-left corner, or nil when there is none.
--- @return number|nil x, number|nil y
function M.position()
	if not _window then return nil end
	return _window:get_position()
end

--- Whether the user is dragging the widget now.
--- @return boolean
function M.is_dragging()
	return _drag ~= nil
end

--- Registers what runs when the user drops the widget somewhere.
--- @param fn function|nil (x, y)
function M.on_moved(fn)
	_on_moved = fn
end

--- Registers what a press on the edited widget does: fn(x, y) in window
--- coordinates answers "done", "resize" or "move".
--- @param fn function|nil
function M.on_edit_press(fn)
	_on_edit_press = fn
end

--- Registers the grip drag: fn(dx, dy, finished) with the pointer's travel.
--- @param fn function|nil
function M.on_resize(fn)
	_on_resize = fn
end

--- The primary monitor's work area: its geometry minus the panels and docks
--- the desktop reserves, or nil when the display will not say.
--- @return table|nil { x, y, w, h }
function M.work_area()
	local g = bind()
	if not g then return nil end
	local ok, rect = pcall(function()
		local display = g.Gdk.Display.get_default()
		local monitor = display:get_primary_monitor() or display:get_monitor(0)
		return monitor:get_workarea()
	end)
	if not ok or not rect then return nil end
	return { x = rect.x, y = rect.y, w = rect.width, h = rect.height }
end

--- Every monitor's geometry, the primary first: where a saved place may be.
--- @return table Array of { x, y, w, h }; empty without a display.
function M.monitor_frames()
	local g = bind()
	if not g then return {} end
	local ok, frames = pcall(function()
		local display = g.Gdk.Display.get_default()
		local primary = display:get_primary_monitor() or display:get_monitor(0)
		local out = {}
		for index = 0, display:get_n_monitors() - 1 do
			local monitor = display:get_monitor(index)
			local rect = monitor:get_geometry()
			local frame = { x = rect.x, y = rect.y, w = rect.width, h = rect.height }
			if monitor == primary then table.insert(out, 1, frame) else out[#out + 1] = frame end
		end
		return out
	end)
	if not ok or type(frames) ~= "table" then return {} end
	return frames
end

--- The primary monitor's geometry.
--- @return table|nil { x, y, w, h }
function M.screen_frame()
	local g = bind()
	if not g then return nil end
	local ok, rect = pcall(function()
		local display = g.Gdk.Display.get_default()
		local monitor = display:get_primary_monitor() or display:get_monitor(0)
		return monitor:get_geometry()
	end)
	if not ok or not rect then return nil end
	return { x = rect.x, y = rect.y, w = rect.width, h = rect.height }
end

--- Where the pointer is, or nil when the display will not say.
--- @return number|nil x, number|nil y
function M.pointer_position()
	local g = bind()
	if not g then return nil end
	local ok, x, y = pcall(function()
		local pointer = g.Gdk.Display.get_default():get_default_seat():get_pointer()
		local _, px, py = pointer:get_position()
		return px, py
	end)
	if not ok then return nil end
	return x, y
end

--- Drains pending GTK events for the widget's window without blocking.
---
--- The widget owns its window and so its event delivery: a draw, a hide and a
--- drag only reach the screen when the default GLib context is iterated, and
--- the tray adapter (which also iterates it) exists only under --tray. Without
--- this the floating widget stayed queued whenever the daemon ran without a
--- tray, though Windows and macOS draw it independently of any tray.
--- @param budget integer|nil Maximum iterations, default 32.
--- @return integer Iterations performed (0 while no window exists).
function M.pump(budget)
	if not _window then return 0 end
	local g = bind()
	if not g then return 0 end
	local context = g.GLib.MainContext.default()
	local done = 0
	for _ = 1, budget or 32 do
		if not context:pending() then break end
		context:iteration(false)
		done = done + 1
	end
	return done
end

-- GTK can enter a Lua callback during any iteration, which LuaJIT forbids from
-- compiled code (the tray's pump carries the same guard).
if jit then jit.off(M.pump) end

--- Destroys the window.
function M.destroy()
	if _window then pcall(function() _window:destroy() end) end
	_window = nil
	_frame = nil
	_drag = nil
	_accessible_name = ""
end

return M
