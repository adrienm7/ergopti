--- metrics/adapters/widget_surface.lua

--- ==============================================================================
--- MODULE: Desktop Widgets, Their Windows (macOS)
--- DESCRIPTION:
--- One hs.canvas for each widget of the desktop, filled with the shapes the shared
--- engine computed (metrics/engine/view/widgets/widget_drawing.lua).
---
--- FEATURES & RATIONALE:
--- 1. Paints a drawing, decides nothing: the lengths, the colors and the texts are the
---    engine's, so Linux and Windows show the same widget.
--- 2. A widget lies just above the icons of the desktop, or above the windows when the
---    user asks. It is on every space, and stays in place while they are shown.
--- 3. A locked widget lets the mouse through to what is under it.
--- 4. A canvas has no element VoiceOver could read: the page of the widgets lists the
---    same sentences as text.
--- ==============================================================================

local M = {}

local hs = hs

local Choices = require("metrics.engine.view.widgets.widget_choices")
local Host = require("metrics.engine.view.widgets.widget_host")
local Logger = require("core.logger.engine.logger")
local TimerScheduler = require("core.events.timer_scheduler")
local TooltipConfig = require("core.ui.ui.tooltip.config")

local LOG = "metrics.adapters.widget_surface"
-- What a canvas tells of the mouse: the button down, up, entering, moving.
local FOLLOWED = { true, true, false, true }
local IGNORED = { false, false, false, false }

-- The open canvases by widget: { canvas, spec, drag }.
local _open = {}
local _handlers = {}





-- =====================================
-- =====================================
-- ======= 1/ Painting =================
-- =====================================
-- =====================================

local function font_of(shape)
	return shape.strong and TooltipConfig.fonts.bold or TooltipConfig.fonts.main
end

--- The width of a text on one line.
local function width_of(text, font, size)
	return hs.drawing.getTextDrawingSize(text, { font = font, size = size }).w
end

--- How many lines a text takes in a width, its words kept whole.
local function lines_of(text, font, size, width)
	local count, line = 1, nil
	for word in text:gmatch("%S+") do
		local longer = line and line .. " " .. word or word
		if line and width_of(longer, font, size) > width then
			count, line = count + 1, word
		else
			line = longer
		end
	end
	return count
end

--- The rise of the letters above the line they stand on, and the height of a line.
local function metrics_of(font, size)
	local info = hs.styledtext.fontInfo({ name = font, size = size })
	return info.ascender, info.ascender - info.descender + info.leading
end

local function points_of(points, zoom)
	local out = {}
	for i = 1, #points, 2 do out[#out + 1] = { x = points[i] * zoom, y = points[i + 1] * zoom } end
	return out
end

local function box(shape, color, zoom)
	local radius = math.min(shape.size, shape.w / 2, shape.h / 2) * zoom
	return { type = "rectangle", action = "fill", fillColor = color, roundedRectRadii = { xRadius = radius, yRadius = radius },
		frame = { x = shape.x * zoom, y = shape.y * zoom, w = shape.w * zoom, h = shape.h * zoom } }
end

local function stroke(coordinates, shape, color, zoom)
	return { type = "segments", action = "stroke", coordinates = coordinates, strokeColor = color,
		strokeWidth = shape.size * zoom, strokeCapStyle = "round", strokeJoinStyle = "round" }
end

local function line(shape, color, zoom)
	return stroke(points_of(shape.points, zoom), shape, color, zoom)
end

--- A part of a circle, clockwise.
local function ring(shape, color, zoom)
	local radius, center = (shape.w - shape.size) / 2, shape.w / 2
	local steps = math.max(1, math.ceil(shape.sweep / shape.step))
	local points = {}
	for i = 0, steps do
		local angle = math.rad(shape.turn + shape.sweep * i / steps)
		points[#points + 1] = shape.x + center + radius * math.cos(angle)
		points[#points + 1] = shape.y + center + radius * math.sin(angle)
	end
	return stroke(points_of(points, zoom), shape, color, zoom)
end

local function area(shape, color, zoom)
	return { type = "segments", action = "fill", closed = true, coordinates = points_of(shape.points, zoom), fillColor = color }
end

--- One line of text, its letters made smaller when it is wider than its box.
local function text(shape, color, zoom)
	local font, size, room = font_of(shape), shape.size * zoom, shape.w * zoom
	local wide = width_of(shape.text, font, size)
	if wide > room then
		size = size * room / wide
		wide = width_of(shape.text, font, size)
	end
	local rise, tall = metrics_of(font, size)
	local x = shape.x * zoom
	if shape.align == "center" then x = x + (room - wide) / 2 end
	if shape.align == "end" then x = x + room - wide end
	-- A point more than measured: a frame of the exact width wraps the last letter.
	return { type = "text", text = shape.text, textFont = font, textSize = size, textColor = color, textLineBreak = "clip",
		frame = { x = x, y = shape.foot * zoom - rise, w = wide + 1, h = tall + 1 } }
end

--- Whether a word is wider than a width: it would be cut in two.
local function cuts_a_word(text, font, size, width)
	for word in text:gmatch("%S+") do
		if width_of(word, font, size) > width then return true end
	end
	return false
end

--- A text of several lines, its letters made smaller while it is taller than its box or
--- one of its words is wider.
local function note(shape, color, zoom)
	local font, size = font_of(shape), shape.size
	local function is_out()
		local _, tall = metrics_of(font, size * zoom)
		return cuts_a_word(shape.text, font, size * zoom, shape.w * zoom)
			or lines_of(shape.text, font, size * zoom, shape.w * zoom) * tall > shape.h * zoom
	end
	while size - shape.step >= shape.least and is_out() do size = size - shape.step end
	return { type = "text", text = shape.text, textFont = font, textSize = size * zoom, textColor = color, textLineBreak = "wordWrap",
		frame = { x = shape.x * zoom, y = shape.y * zoom, w = shape.w * zoom, h = shape.h * zoom } }
end

local PAINT = { box = box, ring = ring, line = line, area = area, text = text, note = note }

--- The elements of the canvas of a widget.
--- @param spec table { drawing, colors, ground, zoom }
--- @return table
function M.elements(spec)
	local out = {}
	for i, shape in ipairs(spec.drawing.shapes) do
		local color = { hex = spec.colors[shape.color], alpha = shape.color == "ground" and spec.ground / Choices.full() or 1 }
		out[i] = PAINT[shape.kind](shape, color, spec.zoom)
	end
	return out
end





-- =====================================
-- =====================================
-- ======= 2/ The Mouse ================
-- =====================================
-- =====================================

--- Hands who follows the mouse.
--- @param handlers table { moving(id, x, y) -> area|nil, dropped(id, x, y), stretched(id, w, h),
---   menu(id) -> rows of the manifest renderer }
function M.listen(handlers)
	_handlers = handlers
end

--- Where the mouse took the canvas, from its place before the drag.
local function taken(entry)
	local at = hs.mouse.absolutePosition()
	return entry.spec.area.x + at.x - entry.drag.x, entry.spec.area.y + at.y - entry.drag.y
end

--- Whether the button that is down asks for a menu: the right one, or the left one with
--- Control, as everywhere on macOS. A canvas gives the same event for every button.
local function asks_for_menu()
	return hs.eventtap.checkMouseButtons().right == true or hs.eventtap.checkKeyboardModifiers().ctrl == true
end

--- Opens the menu of a widget where the mouse is, once the click is over: macOS answers
--- nothing else while a menu is open.
local function open_menu(id)
	local at = hs.mouse.absolutePosition()
	TimerScheduler.after(0, function()
		local item = hs.menubar.new(false)
		if not item then return Logger.error(LOG, "macOS gave no menu for a widget.") end
		local opened, failure = pcall(function()
			item:setMenu(_handlers.menu(id))
			item:popupMenu(at)
		end)
		item:delete()
		if not opened then Logger.error(LOG, "The menu of a widget failed: %s.", tostring(failure)) end
	end)
end

local function follow(entry, id, event, x, y)
	local spec = entry.spec
	if event == "mouseDown" then
		if asks_for_menu() then return open_menu(id) end
		local at = hs.mouse.absolutePosition()
		entry.drag = { x = at.x, y = at.y, is_resize = x >= spec.area.w - spec.grip and y >= spec.area.h - spec.grip }
		return
	end
	if not entry.drag then return end
	local left, top = taken(entry)
	if event == "mouseMove" then
		if entry.drag.is_resize then return end
		local at = _handlers.moving(id, left, top)
		if at then entry.canvas:topLeft({ x = at.x, y = at.y }) end
	elseif event == "mouseUp" then
		local is_resize = entry.drag.is_resize
		entry.drag = nil
		if is_resize then
			_handlers.stretched(id, spec.area.w + left - spec.area.x, spec.area.h + top - spec.area.y)
		else
			_handlers.dropped(id, left, top)
		end
	end
end





-- =====================================
-- =====================================
-- ======= 3/ The Windows ==============
-- =====================================
-- =====================================

local function create(id, spec)
	local canvas = assert(hs.canvas.new(spec.area), "macOS gave no canvas")
	local entry = { canvas = canvas }
	canvas:behavior({ "canJoinAllSpaces", "stationary", "ignoresCycle" })
	canvas:mouseCallback(function(_, event, _, x, y)
		-- A callback already queued can come after the widget was closed.
		if _open[id] ~= entry then return end
		local followed, failure = pcall(follow, entry, id, event, x, y)
		if not followed then Logger.error(LOG, "The mouse on a widget failed: %s.", tostring(failure)) end
	end)
	return entry
end

--- Shows a widget, or shows it again as it is now.
--- @param id integer
--- @param spec table { drawing, area, colors, ground, above, locked, zoom, grip }
function M.show(id, spec)
	local entry = _open[id] or create(id, spec)
	_open[id] = entry
	entry.spec = spec
	local canvas, levels = entry.canvas, hs.canvas.windowLevels
	canvas:frame(spec.area)
	canvas:level(spec.above and levels.floating or levels.desktopIcon + 1)
	-- A canvas that follows no event lets the mouse through.
	canvas:canvasMouseEvents(table.unpack(spec.locked and IGNORED or FOLLOWED))
	canvas:replaceElements(M.elements(spec))
	canvas:show()
end

--- @param id integer
function M.close(id)
	local entry = _open[id]
	if not entry then return end
	_open[id] = nil
	entry.canvas:delete()
end

--- Every screen, the main one first, as the engine places widgets on them.
--- @return table list of { name, area, zoom }; empty while macOS has none.
function M.screens()
	local out = {}
	local primary = hs.screen.primaryScreen()
	for _, screen in ipairs(hs.screen.allScreens() or {}) do
		local frame = screen:frame()
		local entry = Host.screen(screen:getUUID() or screen:name() or "", math.ceil(frame.x), math.ceil(frame.y),
			math.floor(frame.w), math.floor(frame.h))
		if screen == primary then table.insert(out, 1, entry) else out[#out + 1] = entry end
	end
	return out
end

return M
