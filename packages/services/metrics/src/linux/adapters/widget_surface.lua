--- metrics/adapters/widget_surface.lua

--- ==============================================================================
--- MODULE: Desktop Widgets, Their Windows (Linux)
--- DESCRIPTION:
--- One undecorated GTK window for each widget of the desktop, painted with cairo from
--- the shapes the shared engine computed (metrics/engine/view/widgets/widget_drawing.lua).
---
--- FEATURES & RATIONALE:
--- 1. Paints a drawing, decides nothing: the lengths, the colors and the texts are the
---    engine's, so macOS and Windows show the same widget.
--- 2. Ordinary windows, not popups: only those can stay under the others. They are left
---    out of the taskbar, the pager and Alt+Tab, are on every desktop, and never take
---    the focus.
--- 3. A locked widget lets the mouse through to what is under it.
--- 4. The sentence of the engine is the window's name for a screen reader.
--- 5. Degrades to nothing: without lgi, GTK or a display, no widget is shown.
--- ==============================================================================

local M = {}

local Choices = require("metrics.engine.view.widgets.widget_choices")
local GuiStack = require("core.ui.engine.gui_stack")
local Host = require("metrics.engine.view.widgets.widget_host")
local Logger = require("core.logger.engine.shim")
local SystemA11y = require("core.ui.adapters.system_accessibility")

local LOG = "metrics.adapters.widget_surface"
local FONT_FAMILY = "Sans"
-- Pango works in its own units; a pixel size is multiplied by this to get them.
local PANGO_SCALE = 1024 -- system-api: PANGO_SCALE
local PRIMARY_BUTTON = 1 -- system-api: GDK_BUTTON_PRIMARY
local SECONDARY_BUTTON = 3 -- system-api: GDK_BUTTON_SECONDARY

-- nil until probed; false when this machine cannot draw.
local _gtk = nil
-- The open windows by widget: { window, spec, drag, name }.
local _open = {}
-- The menu of the last right click: GTK forgets one that nothing holds.
local _menu = nil
local _handlers = {}





-- =====================================
-- =====================================
-- ======= 1/ Binding ==================
-- =====================================
-- =====================================

--- Binds lgi and the GTK namespaces, or records that it cannot.
--- @return table|nil
local function bind()
	if _gtk ~= nil then return _gtk or nil end
	_gtk = false
	local ok_lgi, lgi = pcall(require, "lgi")
	if not ok_lgi or type(lgi) ~= "table" then
		Logger.info(LOG, "lgi is not installed: no desktop widget on this machine.")
		return nil
	end
	local ok, bound = pcall(function()
		local has_atk, atk = pcall(lgi.require, "Atk")
		return { Gtk = lgi.require("Gtk", "3.0"), Gdk = lgi.require("Gdk", "3.0"), cairo = lgi.cairo,
			Pango = lgi.require("Pango"), PangoCairo = lgi.require("PangoCairo"), GLib = lgi.GLib, Atk = has_atk and atk or nil }
	end)
	if not ok or type(bound) ~= "table" or GuiStack.display_absent(lgi) then
		Logger.info(LOG, "GTK 3 has no display to draw on: no desktop widget.")
		return nil
	end
	_gtk = bound
	SystemA11y.ensure_started()
	return _gtk
end

--- Test seam: forces the binding without touching a library.
--- @param value table|false|nil
function M._set_binding_for_test(value)
	_gtk, _open = value, {}
end

--- Whether a widget can be drawn at all.
--- @return boolean
function M.is_available()
	return bind() ~= nil
end





-- =====================================
-- =====================================
-- ======= 2/ Painting =================
-- =====================================
-- =====================================

local function set_color(cr, hex, alpha)
	local r, g, b = hex:match("^#(%x%x)(%x%x)(%x%x)$")
	if not r then error("not a #rrggbb color: " .. tostring(hex)) end
	cr:set_source_rgba(tonumber(r, 16) / 255, tonumber(g, 16) / 255, tonumber(b, 16) / 255, alpha)
end

--- A rectangle with round corners.
local function box(cr, shape)
	local x, y, w, h = shape.x, shape.y, shape.w, shape.h
	local radius = math.min(shape.size, w / 2, h / 2)
	if radius <= 0 then
		cr:rectangle(x, y, w, h)
		return cr:fill()
	end
	cr:new_sub_path()
	cr:arc(x + w - radius, y + radius, radius, -math.pi / 2, 0)
	cr:arc(x + w - radius, y + h - radius, radius, 0, math.pi / 2)
	cr:arc(x + radius, y + h - radius, radius, math.pi / 2, math.pi)
	cr:arc(x + radius, y + radius, radius, math.pi, 3 * math.pi / 2)
	cr:close_path()
	cr:fill()
end

local function ring(cr, shape)
	cr:new_sub_path()
	cr:set_line_width(shape.size)
	cr:set_line_cap("ROUND")
	cr:arc(shape.x + shape.w / 2, shape.y + shape.w / 2, (shape.w - shape.size) / 2, math.rad(shape.turn),
		math.rad(shape.turn + shape.sweep))
	cr:stroke()
end

local function trace(cr, points)
	cr:new_path()
	for i = 1, #points, 2 do cr:line_to(points[i], points[i + 1]) end
end

local function line(cr, shape)
	trace(cr, shape.points)
	cr:set_line_width(shape.size)
	cr:set_line_cap("ROUND")
	cr:set_line_join("ROUND")
	cr:stroke()
end

local function area(cr, shape)
	trace(cr, shape.points)
	cr:close_path()
	cr:fill()
end

--- A text laid out with letters of a size.
local function layout_of(cr, g, shape, size)
	local layout = g.PangoCairo.create_layout(cr)
	-- Grayscale edges: subpixel antialiasing assumes an opaque background in a known
	-- pixel order, and paints color fringes on a translucent ground.
	local options = g.cairo.FontOptions.create()
	options:set_antialias("GRAY")
	g.PangoCairo.context_set_font_options(layout:get_context(), options)
	layout:context_changed()
	local description = g.Pango.FontDescription.from_string(FONT_FAMILY .. (shape.strong and " Bold" or ""))
	description:set_absolute_size(size * PANGO_SCALE)
	layout:set_font_description(description)
	layout:set_text(shape.text, -1)
	return layout
end

--- One line of text, its letters made smaller when it is wider than its box.
local function text(cr, g, shape)
	local layout = layout_of(cr, g, shape, shape.size)
	local _, logical = layout:get_pixel_extents()
	if logical.width > shape.w then
		layout = layout_of(cr, g, shape, shape.size * shape.w / logical.width)
		_, logical = layout:get_pixel_extents()
	end
	local x = shape.x
	if shape.align == "center" then x = x + (shape.w - logical.width) / 2 end
	if shape.align == "end" then x = x + shape.w - logical.width end
	cr:move_to(x, shape.foot - layout:get_baseline() / PANGO_SCALE)
	g.PangoCairo.show_layout(cr, layout)
end

--- Whether a word is wider than its box: it would be cut in two.
local function cuts_a_word(cr, g, shape, size)
	for word in shape.text:gmatch("%S+") do
		local _, logical = layout_of(cr, g, { text = word, strong = shape.strong }, size):get_pixel_extents()
		if logical.width > shape.w then return true end
	end
	return false
end

--- A text of several lines, its letters made smaller while it is taller than its box or
--- one of its words is wider.
local function note(cr, g, shape)
	local size, layout = shape.size, nil
	repeat
		local is_cut = cuts_a_word(cr, g, shape, size)
		layout = layout_of(cr, g, shape, size)
		layout:set_width(shape.w * PANGO_SCALE)
		layout:set_wrap("WORD_CHAR")
		local _, logical = layout:get_pixel_extents()
		size = size - shape.step
	until logical.height <= shape.h and not is_cut or size < shape.least
	cr:move_to(shape.x, shape.y)
	g.PangoCairo.show_layout(cr, layout)
end

local PAINT = { box = box, ring = ring, line = line, area = area, text = text, note = note }

--- Paints a widget. The live test paints into an image and reads its pixels back.
--- @param cr userdata Cairo context.
--- @param spec table { drawing, colors, ground, zoom }
function M.paint(cr, spec)
	local g = bind()
	if not g then return end
	-- Transparent first, so the corners outside the ground show the desktop.
	cr:set_operator("SOURCE")
	cr:set_source_rgba(0, 0, 0, 0)
	cr:paint()
	cr:set_operator("OVER")
	cr:save()
	cr:scale(spec.zoom, spec.zoom)
	for _, shape in ipairs(spec.drawing.shapes) do
		set_color(cr, spec.colors[shape.color], shape.color == "ground" and spec.ground / Choices.full() or 1)
		local paint = PAINT[shape.kind]
		if shape.kind == "text" or shape.kind == "note" then paint(cr, g, shape) else paint(cr, shape) end
	end
	cr:restore()
end





-- =====================================
-- =====================================
-- ======= 3/ The Mouse ================
-- =====================================
-- =====================================

--- Calls a handler, logging rather than raising inside a GTK callback.
local function call(name, ...)
	local handler = _handlers[name]
	if not handler then return nil end
	local ok, result = pcall(handler, ...)
	if ok then return result end
	Logger.error(LOG, "The %s of a widget failed: %s.", name, tostring(result))
	return nil
end

--- Whether a place of a window is in the corner that resizes it.
local function is_grip(entry, x, y)
	local at, grip = entry.spec.area, entry.spec.grip
	return x >= at.w - grip and y >= at.h - grip
end

--- One row of the menu, as the manifest renderer gives it: { title, fn, disabled }.
local function menu_item(g, row)
	if row.title == "-" then return g.Gtk.SeparatorMenuItem() end
	local item = g.Gtk.MenuItem({ label = row.title })
	item:set_sensitive(not row.disabled)
	item.on_activate = function()
		local ok, failure = pcall(row.fn)
		if not ok then Logger.error(LOG, "A row of the menu of a widget failed: %s.", tostring(failure)) end
	end
	return item
end

--- Opens the menu of a widget where the mouse is.
local function open_menu(entry)
	local rows = call("menu", entry.id)
	if not rows then return end
	_menu = _gtk.Gtk.Menu()
	for _, row in ipairs(rows) do _menu:append(menu_item(_gtk, row)) end
	_menu:show_all()
	-- No event is given: GTK then takes the one being handled.
	_menu:popup_at_pointer(nil)
end

local function on_press(entry, event)
	if event.button == SECONDARY_BUTTON and not entry.spec.locked then
		open_menu(entry)
		return true
	end
	if event.button ~= PRIMARY_BUTTON or entry.spec.locked then return false end
	entry.drag = { is_resize = is_grip(entry, event.x, event.y), x = event.x_root, y = event.y_root }
	return true
end

--- Where the mouse took the window, from its place before the drag.
local function taken(entry, event)
	return entry.spec.area.x + event.x_root - entry.drag.x, entry.spec.area.y + event.y_root - entry.drag.y
end

local function on_motion(entry, event)
	if not entry.drag then
		local cursor = not entry.spec.locked and is_grip(entry, event.x, event.y) and "nwse-resize" or "default"
		if cursor ~= entry.cursor then
			entry.cursor = cursor
			local window = entry.window:get_window()
			if window then window:set_cursor(_gtk.Gdk.Cursor.new_from_name(window:get_display(), cursor)) end
		end
		return false
	end
	if entry.drag.is_resize then return true end
	local at = call("moving", entry.id, taken(entry, event))
	if at then entry.window:move(at.x, at.y) end
	return true
end

local function on_release(entry, event)
	if not entry.drag or event.button ~= PRIMARY_BUTTON then return false end
	local x, y = taken(entry, event)
	local is_resize = entry.drag.is_resize
	entry.drag = nil
	if is_resize then
		local at = entry.spec.area
		call("stretched", entry.id, at.w + x - at.x, at.h + y - at.y)
	else
		call("dropped", entry.id, x, y)
	end
	return true
end

--- Hands who follows the mouse.
--- @param handlers table { moving(id, x, y) -> area|nil, dropped(id, x, y), stretched(id, w, h),
---   menu(id) -> rows of the manifest renderer }
function M.listen(handlers)
	_handlers = handlers
end





-- =====================================
-- =====================================
-- ======= 4/ The Windows ==============
-- =====================================
-- =====================================

--- Creates the window of a widget.
local function create(g, id)
	local window = g.Gtk.Window({ type = "TOPLEVEL" })
	local entry = { id = id, window = window, cursor = "default" }
	window:set_app_paintable(true)
	window:set_decorated(false)
	window:set_type_hint("UTILITY")
	window:set_skip_taskbar_hint(true)
	window:set_skip_pager_hint(true)
	window:set_accept_focus(false)
	window:set_focus_on_map(false)
	window:stick()
	local visual = window:get_screen():get_rgba_visual()
	if visual then window:set_visual(visual) end
	window:add_events(g.Gdk.EventMask.BUTTON_PRESS_MASK + g.Gdk.EventMask.BUTTON_RELEASE_MASK
		+ g.Gdk.EventMask.POINTER_MOTION_MASK)
	window.on_draw = function(_, cr)
		local ok, failure = pcall(M.paint, cr, entry.spec)
		if not ok then Logger.error(LOG, "Painting a widget failed: %s.", tostring(failure)) end
		return true
	end
	window.on_button_press_event = function(_, event) return on_press(entry, event) end
	window.on_motion_notify_event = function(_, event) return on_motion(entry, event) end
	window.on_button_release_event = function(_, event) return on_release(entry, event) end
	-- A desktop that closes every window must not take the widgets for good.
	window.on_delete_event = function() return true end
	return entry
end

--- Shows a widget, or shows it again as it is now.
--- @param id integer
--- @param spec table { drawing, area, colors, ground, above, locked, zoom, grip }
function M.show(id, spec)
	local g = bind()
	if not g then return end
	local entry = _open[id] or create(g, id)
	_open[id] = entry
	entry.spec = spec
	local window = entry.window
	window:set_keep_above(spec.above)
	window:set_keep_below(not spec.above)
	window:set_default_size(spec.area.w, spec.area.h)
	window:set_size_request(spec.area.w, spec.area.h)
	window:resize(spec.area.w, spec.area.h)
	window:move(spec.area.x, spec.area.y)
	window:input_shape_combine_region(spec.locked and g.cairo.Region.create() or nil)
	if entry.said ~= spec.drawing.said and SystemA11y.settings().screen_reader
		and SystemA11y.name_window(window, g.Atk, nil, spec.drawing.said) then
		entry.said = spec.drawing.said
	end
	if not window:get_visible() then
		window:show_all()
		-- A window manager may place a window as it first shows it.
		window:move(spec.area.x, spec.area.y)
	end
	window:queue_draw()
end

--- @param id integer
function M.close(id)
	local entry = _open[id]
	if not entry then return end
	_open[id] = nil
	-- Nothing more may run the events of GTK once the last widget is gone.
	local display = entry.window:get_display()
	entry.window:destroy()
	display:flush()
end

--- Every monitor, the primary first, as the engine places widgets on them.
--- @return table list of { name, area, zoom }; empty without a display.
function M.screens()
	local g = bind()
	if not g then return {} end
	local ok, screens = pcall(function()
		local display = g.Gdk.Display.get_default()
		local primary = display:get_primary_monitor() or display:get_monitor(0)
		local out, seen = {}, {}
		for index = 0, display:get_n_monitors() - 1 do
			local monitor = display:get_monitor(index)
			local rect = monitor:get_workarea()
			-- Two monitors of one model are told apart by their order.
			local model = monitor:get_model() or ""
			seen[model] = (seen[model] or 0) + 1
			local name = seen[model] == 1 and model or model .. " " .. seen[model]
			local screen = Host.screen(name, rect.x, rect.y, rect.width, rect.height)
			if monitor == primary then table.insert(out, 1, screen) else out[#out + 1] = screen end
		end
		return out
	end)
	return ok and screens or {}
end

--- Whether a window is open: the GTK events are then this module's to run.
--- @return boolean
function M.is_open()
	return next(_open) ~= nil
end

--- Runs the pending GTK events without waiting for any: the tray does so only where
--- there is one.
--- @param budget integer The most events.
function M.pump(budget)
	if not M.is_open() then return end
	local context = _gtk.GLib.MainContext.default()
	for _ = 1, budget do
		if not context:pending() then return end
		context:iteration(false)
	end
end

-- GTK can enter a Lua callback during any iteration, which LuaJIT forbids from
-- compiled code.
if jit then jit.off(M.pump) end

return M
