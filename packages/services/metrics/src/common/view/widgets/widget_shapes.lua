--- common/metrics/engine/view/widgets/widget_shapes.lua

--- ==============================================================================
--- MODULE: Desktop Widgets, What They Are Made Of
--- DESCRIPTION:
--- The shapes a widget is made of and how each is added to a drawing. Written in the
--- small shared Lua: codegen-widgets.cjs turns it into AutoHotkey for Windows. GDI+,
--- hs.canvas and Cairo only paint the shapes, and the page of the widgets shows the same.
---
--- FEATURES & RATIONALE:
--- 1. A length is in tenths of a unit; the painter multiplies it by the size the user
---    chose and by the scale of the screen. No pixel is known here.
--- 2. A color is the name of a role; the palette of the appearance and of the color
---    the user chose gives its value.
--- 3. A text has a box. A painter that measures it wider makes it smaller, so no
---    language and no font leaves the box.
--- ==============================================================================

local Host = require("metrics.engine.view.widgets.widget_host")

local M = {}

-- One cell of the desktop's grid, the space between two, and the margin inside a widget.
local CELL = 880
local GAP = 120
local PAD = 130
local RADIUS = 220
local TITLE_TALL = 135
local SMALL_TALL = 125
local LINE = 180
-- What the letters take of the box of a text, where they stand in it, in percent, how
-- small those of a note may be and by how much they shrink at a time.
local LETTERS = 90
local BASELINE = 82
local LEAST_NOTE = 70
local NOTE_STEP = 5
local QUARTER_TURN = 90
-- How far apart the points of a ring are, in degrees: closer than an eye sees.
local RING_STEP = 3
local NO_TEXT = ""

--- One thing to paint.
--- @class Shape
--- @field kind string "box", "text", "note" (a text of several lines), "ring", "line" or "area".
--- @field x integer
--- @field y integer
--- @field w integer
--- @field h integer
--- @field color string The name of a role.
--- @field size integer The rounding of a box, the size of a text's letters, the thickness of a ring or a line.
--- @field least integer How small the letters may be made so the text stays in its box.
--- @field step integer What the letters of a note lose each time it does not fit; the degrees between two points of a ring.
--- @field foot integer Where the letters of a text of one line stand, from the top of the drawing.
--- @field text string
--- @field align string "start", "center" or "end".
--- @field strong boolean A text in bold.
--- @field turn integer Where a ring starts, in degrees clockwise from its right, as every system counts.
--- @field sweep integer How far it goes, in degrees.
--- @field points list<integer> The places of a line or an area: x, y, x, y…

--- A widget, ready to paint.
--- @class Drawing
--- @field w integer
--- @field h integer
--- @field pad integer The margin inside it.
--- @field room integer Its width between the margins.
--- @field top integer Where what is under its title begins.
--- @field title integer The height of its title.
--- @field small integer The height of a small text.
--- @field said string What a screen reader says.
--- @field shapes list<Shape>

--- What the user asked of a widget.
--- @class Ask
--- @field form string A form of widgets.toml.
--- @field metric string
--- @field columns integer
--- @field rows integer
--- @field days integer The period.
--- @field goal integer What a day must reach.
--- @field mirrored boolean Whether the language reads from right to left.





-- =====================================
-- =====================================
-- ======= 1/ Shapes ===================
-- =====================================
-- =====================================

--- The length of some cells and of the spaces between them.
--- @param cells integer
--- @return integer
function M.length(cells)
	return cells * CELL + (cells - 1) * GAP
end

--- @param kind string
--- @param x integer
--- @param y integer
--- @param w integer
--- @param h integer
--- @param color string
--- @param size integer
--- @return Shape
function M.shape(kind, x, y, w, h, color, size)
	local points = {} --- @type list<integer>
	local made = { kind = kind, x = x, y = y, w = w, h = h, color = color, size = size, text = NO_TEXT, align = "start",
		strong = false, turn = 0, sweep = 0, least = 0, step = 0, foot = 0,
		points = points } --- @type Shape
	return made
end

--- @param drawing Drawing
--- @param x integer
--- @param y integer
--- @param w integer
--- @param h integer
--- @param color string
--- @param size integer
function M.box(drawing, x, y, w, h, color, size)
	if w > 0 and h > 0 then Host.add(drawing.shapes, M.shape("box", x, y, w, h, color, size)) end
end

--- @param drawing Drawing
--- @param x integer
--- @param y integer
--- @param w integer
--- @param h integer
--- @param color string
--- @param text string
--- @param align string
--- @param strong boolean
function M.write(drawing, x, y, w, h, color, text, align, strong)
	if text == NO_TEXT then return end
	local made = M.shape("text", x, y, w, h, color, Host.divide(h * LETTERS, 100))
	made.foot = y + Host.divide(h * BASELINE, 100)
	made.text = text
	made.align = align
	made.strong = strong
	Host.add(drawing.shapes, made)
end

--- A text of several lines, made smaller when it does not fit.
--- @param drawing Drawing
--- @param x integer
--- @param y integer
--- @param w integer
--- @param h integer
--- @param color string
--- @param text string
function M.note(drawing, x, y, w, h, color, text)
	local made = M.shape("note", x, y, w, h, color, SMALL_TALL)
	made.least = LEAST_NOTE
	made.step = NOTE_STEP
	made.text = text
	Host.add(drawing.shapes, made)
end

--- A part of a circle, from the top and clockwise.
--- @param drawing Drawing
--- @param x integer
--- @param y integer
--- @param across integer
--- @param color string
--- @param size integer
--- @param turn integer
--- @param sweep integer
function M.ring(drawing, x, y, across, color, size, turn, sweep)
	if sweep <= 0 then return end
	local made = M.shape("ring", x, y, across, across, color, size)
	made.turn = turn - QUARTER_TURN
	made.sweep = sweep
	made.step = RING_STEP
	Host.add(drawing.shapes, made)
end

--- The drawing as a language that reads from right to left has it: every place from the other side, clocks aside.
--- @param drawing Drawing
function M.mirror(drawing)
	for _, made in ipairs(drawing.shapes) do
		made.x = drawing.w - made.x - made.w
		if made.align == "start" then made.align = "end" elseif made.align == "end" then made.align = "start" end
		local points = {} --- @type list<integer>
		local is_x = true
		for _, place in ipairs(made.points) do
			if is_x then Host.add(points, drawing.w - place) else Host.add(points, place) end
			is_x = not is_x
		end
		made.points = points
	end
end

--- The title at the top, and a short text at its end.
--- @param drawing Drawing
--- @param title string
--- @param aside string
function M.head(drawing, title, aside)
	local room = drawing.room
	if aside == NO_TEXT then
		M.write(drawing, PAD, PAD, room, TITLE_TALL, "muted", title, "start", true)
		return
	end
	local third = Host.divide(room, 3)
	M.write(drawing, PAD, PAD, room - third, TITLE_TALL, "muted", title, "start", true)
	M.write(drawing, PAD + room - third, PAD, third, TITLE_TALL, "muted", aside, "end", false)
end

--- An empty widget with its ground.
--- @param columns integer
--- @param rows integer
--- @return Drawing
function M.fresh(columns, rows)
	local shapes = {} --- @type list<Shape>
	local w = M.length(columns)
	local drawing = { w = w, h = M.length(rows), pad = PAD, room = w - PAD - PAD, top = PAD + LINE, title = TITLE_TALL,
		small = SMALL_TALL, said = NO_TEXT, shapes = shapes } --- @type Drawing
	M.box(drawing, 0, 0, w, drawing.h, "ground", RADIUS)
	return drawing
end





-- =====================================
-- =====================================
-- ======= 2/ For The Page =============
-- =====================================
-- =====================================

--- @param name string
--- @param value string
--- @return string
local function text_field(name, value)
	return "\"" .. name .. "\":" .. Host.quote(value) .. ","
end

--- @param name string
--- @param value integer
--- @return string
local function number_field(name, value)
	return "\"" .. name .. "\":" .. Host.digits(value) .. ","
end

--- @param made Shape
--- @return string
local function shape_json(made)
	local points = {} --- @type list<string>
	for _, place in ipairs(made.points) do Host.add(points, Host.digits(place)) end
	local strong = "false"
	if made.strong then strong = "true" end
	return "{" .. text_field("kind", made.kind) .. number_field("x", made.x) .. number_field("y", made.y)
		.. number_field("w", made.w) .. number_field("h", made.h) .. text_field("color", made.color)
		.. number_field("size", made.size) .. number_field("least", made.least) .. number_field("step", made.step) .. number_field("foot", made.foot)
		.. text_field("text", made.text) .. text_field("align", made.align)
		.. "\"strong\":" .. strong .. "," .. number_field("turn", made.turn) .. number_field("sweep", made.sweep)
		.. "\"points\":[" .. Host.join(points, ",") .. "]}"
end

--- A drawing as JSON.
--- @param drawing Drawing
--- @return string
function M.json(drawing)
	local shapes = {} --- @type list<string>
	for _, made in ipairs(drawing.shapes) do Host.add(shapes, shape_json(made)) end
	return "{" .. number_field("w", drawing.w) .. number_field("h", drawing.h) .. text_field("said", drawing.said)
		.. "\"shapes\":[" .. Host.join(shapes, ",") .. "]}"
end

return M
