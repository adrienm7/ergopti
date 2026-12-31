--- common/metrics/engine/view/widgets/widget_keyboard.lua

--- ==============================================================================
--- MODULE: Desktop Widgets, Those That Show The Keys
--- DESCRIPTION:
--- How often each key is pressed, on a drawing of the keyboard, and what each hand and
--- each finger does. Written in the small shared Lua: codegen-widgets.cjs turns it into
--- AutoHotkey for Windows.
---
--- FEATURES & RATIONALE:
--- 1. Only the keys that write are drawn: some systems never count the others, and a key
---    in the color of « never pressed » would say something false of them.
--- 2. The hands are those of the statistics windows (azerty.json), so both give the same
---    balance.
--- 3. The left of a keyboard stays on the left in a language written from right to left.
--- ==============================================================================

local Host = require("metrics.engine.view.widgets.widget_host")
local Catalogue = require("metrics.engine.view.widgets.widget_catalogue")
local Figures = require("metrics.engine.view.widgets.widget_figures")
local Shapes = require("metrics.engine.view.widgets.widget_shapes")
local Words = require("metrics.engine.view.widgets.widget_words")

local M = {}

local FINGERS = 10
local HAND = 5
local ROWS = 4
local BOARD_ROWS = 5
local HOME_ROW = 3
-- The width of the drawn keys, in hundredths of a key.
local BOARD_WIDE = 1375
local KEY = 100
local HEAT_STEPS = 5
local WHOLE = 100
local NO_TEXT = ""
-- Where the fields of Catalogue.keys() are, from the end: its first ones are codes.
local FROM_FINGER = 4
local FROM_ROW = 3
local FROM_LEFT = 2
local FROM_WIDTH = 1

--- A key and how often it was pressed.
--- @class Stroke
--- @field finger integer 1 is the leftmost little finger, 10 the rightmost.
--- @field code string Its KeyboardEvent.code.
--- @field row integer 1 is the row of the digits, 5 that of the space bar; 0 when it is not drawn.
--- @field left integer Its left edge, in hundredths of a key.
--- @field wide integer
--- @field count integer





-- =====================================
-- =====================================
-- ======= 1/ Counting =================
-- =====================================
-- =====================================

--- @param facts Facts
--- @return list<Stroke>
local function strokes_of(facts)
	local known = {} --- @type map<string, Rank>
	for _, rank in ipairs(facts.ranks) do known[rank.name] = rank end
	local out = {} --- @type list<Stroke>
	for _, line in ipairs(Catalogue.keys()) do
		local parts = Host.split(line, " ")
		local count = 0
		for i = 1, #parts - FROM_FINGER do
			local held = known[Host.item(parts, i)]
			if held ~= nil then count = count + held.count end
		end
		local made = { code = Host.item(parts, 1), finger = Host.to_number(Host.item(parts, #parts - FROM_FINGER + 1)),
			row = Host.to_number(Host.item(parts, #parts - FROM_ROW + 1)),
			left = Host.to_number(Host.item(parts, #parts - FROM_LEFT + 1)),
			wide = Host.to_number(Host.item(parts, #parts - FROM_WIDTH + 1)), count = count } --- @type Stroke
		Host.add(out, made)
	end
	return out
end

--- What each finger pressed, from the left.
--- @param strokes list<Stroke>
--- @return list<integer>
local function by_finger(strokes)
	local out = {} --- @type list<integer>
	for finger = 1, FINGERS do
		local count = 0
		for _, stroke in ipairs(strokes) do
			if stroke.finger == finger then count = count + stroke.count end
		end
		Host.add(out, count)
	end
	return out
end

--- What was pressed on each of the four rows of characters, that of the digits first.
--- @param strokes list<Stroke>
--- @return list<integer>
local function by_row(strokes)
	local out = {} --- @type list<integer>
	for row = 1, ROWS do
		local count = 0
		for _, stroke in ipairs(strokes) do
			if stroke.row == row then count = count + stroke.count end
		end
		Host.add(out, count)
	end
	return out
end

--- What some of the numbers of a list add up to.
--- @param values list<integer>
--- @param from integer
--- @param to integer
--- @return integer
local function total(values, from, to)
	local count = 0
	for i = from, to do count = count + Host.item(values, i) end
	return count
end

--- A part in percent, a half rounded up; none() of nothing.
--- @param part integer
--- @param whole integer
--- @return integer
local function percent(part, whole)
	if whole <= 0 then return Figures.none() end
	return Host.divide(part * WHOLE * 2 + whole, whole * 2)
end

--- @param value integer
--- @return string
local function percent_text(value)
	return Words.written("clean", value)
end





-- =====================================
-- =====================================
-- ======= 2/ The Keyboard =============
-- =====================================
-- =====================================

--- Where something of the keyboard goes: the drawing is turned over afterwards in a
--- language written from right to left, so it is turned over here first.
--- @param drawing Drawing
--- @param ask Ask
--- @param x integer
--- @param w integer
--- @return integer
local function kept(drawing, ask, x, w)
	if ask.mirrored then return drawing.w - x - w end
	return x
end

--- Where a key starts, the keyboard in the middle.
--- @param drawing Drawing
--- @param ask Ask
--- @param stroke Stroke
--- @param unit integer The side of a key.
--- @return integer
local function left_of(drawing, ask, stroke, unit)
	local space = Host.divide(unit, 8)
	local start = drawing.pad + Host.divide(drawing.room + space - Host.divide(BOARD_WIDE * unit, KEY), 2)
	return kept(drawing, ask, start + Host.divide(stroke.left * unit, KEY), Host.divide(stroke.wide * unit, KEY) - space)
end

--- The bar an index finger feels under it, on the two keys that have one.
--- @param drawing Drawing
--- @param ask Ask
--- @param stroke Stroke
--- @param y integer The top of the keyboard.
--- @param unit integer The side of a key.
local function draw_mark(drawing, ask, stroke, y, unit)
	local space = Host.divide(unit, 8)
	local wide = Host.divide(unit, 3)
	local tall = Host.divide(unit, 14)
	Shapes.box(drawing, left_of(drawing, ask, stroke, unit) + Host.divide(unit - space - wide, 2),
		y + stroke.row * unit - space - tall - tall, wide, tall, "series", Host.divide(tall, 2))
end

--- One key and what it types, at its place on the keyboard.
--- @param drawing Drawing
--- @param ask Ask
--- @param stroke Stroke
--- @param y integer The top of the keyboard.
--- @param unit integer The side of a key.
--- @param color string
--- @param letter string
local function draw_key(drawing, ask, stroke, y, unit, color, letter)
	local space = Host.divide(unit, 8)
	local w = Host.divide(stroke.wide * unit, KEY) - space
	local x = left_of(drawing, ask, stroke, unit)
	local top = y + (stroke.row - 1) * unit
	Shapes.box(drawing, x, top, w, unit - space, color, Host.divide(unit, 6))
	if letter == NO_TEXT then return end
	local tall = Host.divide(unit * 3, 5)
	Shapes.write(drawing, x, top + Host.divide(unit - space - tall, 2), w, tall, "ink", letter, "center", stroke.row == HOME_ROW)
end

--- @param drawing Drawing
--- @param ask Ask
--- @param strokes list<Stroke>
--- @param y integer
--- @param unit integer The side of a key.
local function draw_board(drawing, ask, strokes, y, unit)
	-- The space bar, pressed far more than any letter, would leave them all pale.
	local most = 1
	for _, stroke in ipairs(strokes) do
		if stroke.row > 0 and stroke.row <= ROWS and stroke.count > most then most = stroke.count end
	end
	for _, stroke in ipairs(strokes) do
		if stroke.row > 0 then
			local color = "track"
			if stroke.count > most then
				color = "heat" .. Host.digits(HEAT_STEPS)
			elseif stroke.count > 0 then
				color = "heat" .. Host.digits(1 + Host.divide((stroke.count - 1) * HEAT_STEPS, most))
			end
			draw_key(drawing, ask, stroke, y, unit, color, NO_TEXT)
		end
	end
end

--- @return list<string>
local function row_names()
	local out = {} --- @type list<string>
	Host.add(out, Host.text("layout_analysis.metric.number_row"))
	Host.add(out, Host.text("layout_analysis.metric.top_row"))
	Host.add(out, Host.text("layout_analysis.metric.home_row"))
	Host.add(out, Host.text("layout_analysis.metric.bottom_row"))
	return out
end

--- The share of each row, under one another.
--- @param drawing Drawing
--- @param rows list<integer>
--- @param y integer
--- @param step integer
local function draw_rows(drawing, rows, y, step)
	local names = row_names()
	local all = total(rows, 1, ROWS)
	local third = Host.divide(drawing.room, 3)
	local bar = drawing.room - third - 500
	for i = 1, ROWS do
		local top = y + (i - 1) * step
		local value = percent(Host.item(rows, i), all)
		Shapes.write(drawing, drawing.pad, top, third - 80, drawing.small + 20, "ink", Host.item(names, i), "start", i == HOME_ROW)
		Shapes.box(drawing, drawing.pad + third, top + 20, bar, 110, "track", 55)
		local wide = Host.divide(value * bar, WHOLE)
		if value > 0 and wide < 110 then wide = 110 end
		local color = "soft"
		if i == HOME_ROW then color = "series" end
		Shapes.box(drawing, drawing.pad + third, top + 20, wide, 110, color, 55)
		Shapes.write(drawing, drawing.pad + third + bar, top, 500, drawing.small + 20, "ink", percent_text(value), "end", true)
	end
end





-- =====================================
-- =====================================
-- ======= 3/ The Hands ================
-- =====================================
-- =====================================

--- The share of each hand above one bar cut where they meet.
--- @param drawing Drawing
--- @param ask Ask
--- @param left integer In percent.
--- @param y integer
--- @param tall integer The height of the figures.
--- @param before string What comes before the figure of the left hand.
--- @param after string The same for the right one.
local function draw_balance(drawing, ask, left, y, tall, before, after)
	local half = Host.divide(drawing.room, 2) - 40
	local right = Figures.none()
	if left >= 0 then right = WHOLE - left end
	local first = "start"
	local last = "end"
	if ask.mirrored then
		first = "end"
		last = "start"
	end
	Shapes.write(drawing, kept(drawing, ask, drawing.pad, half), y, half, tall, "ink", before .. percent_text(left), first, true)
	Shapes.write(drawing, kept(drawing, ask, drawing.pad + drawing.room - half, half), y, half, tall, "ink",
		after .. percent_text(right), last, true)
	local top = y + tall + 40
	if left < 0 then
		Shapes.box(drawing, drawing.pad, top, drawing.room, 110, "track", 40)
		return
	end
	local space = 30
	local wide = Host.divide((drawing.room - space) * left, WHOLE)
	local rest = drawing.room - space - wide
	Shapes.box(drawing, kept(drawing, ask, drawing.pad, wide), top, wide, 110, "series", 40)
	Shapes.box(drawing, kept(drawing, ask, drawing.pad + wide + space, rest), top, rest, 110, "soft", 40)
end

--- What each finger does, the hands apart.
--- @param drawing Drawing
--- @param ask Ask
--- @param fingers list<integer>
--- @param y integer
--- @param h integer
local function draw_fingers(drawing, ask, fingers, y, h)
	local most = Figures.largest(fingers)
	local step = Host.divide(drawing.room * 10, FINGERS * 10 + 8)
	local space = Host.divide(step, 5)
	for i = 1, FINGERS do
		local x = drawing.pad + (i - 1) * step
		local color = "series"
		if i > HAND then
			x = x + Host.divide(step * 8, 10) + space
			color = "soft"
		end
		local tall = 0
		if most > 0 then tall = Host.divide(Host.item(fingers, i) * h, most) end
		if tall < 16 then
			tall = 16
			color = "track"
		end
		local round = 40
		if tall < 80 then round = Host.divide(tall, 2) end
		Shapes.box(drawing, kept(drawing, ask, x, step - space), y + h - tall, step - space, tall, color, round)
	end
end

--- @return list<string>
local function finger_names()
	local out = {} --- @type list<string>
	Host.add(out, Host.text("ui_typing.finger.r_pinky"))
	Host.add(out, Host.text("ui_typing.finger.r_ring"))
	Host.add(out, Host.text("ui_typing.finger.r_mid"))
	Host.add(out, Host.text("ui_typing.finger.r_idx"))
	Host.add(out, Host.text("ui_typing.finger.r_thumb"))
	Host.add(out, Host.text("ui_typing.finger.l_thumb"))
	Host.add(out, Host.text("ui_typing.finger.l_idx"))
	Host.add(out, Host.text("ui_typing.finger.l_mid"))
	Host.add(out, Host.text("ui_typing.finger.l_ring"))
	Host.add(out, Host.text("ui_typing.finger.l_pinky"))
	return out
end

--- « Left hand 48 %, Right hand 52 % ».
--- @param left integer
--- @return string
local function said_hands(left)
	if left < 0 then return Host.text("widgets.nothing_yet") end
	return Host.text("widgets.hand_left") .. " " .. percent_text(left) .. ", "
		.. Host.text("widgets.hand_right") .. " " .. percent_text(WHOLE - left)
end





-- =====================================
-- =====================================
-- ======= 4/ The Widgets ==============
-- =====================================
-- =====================================

--- The keyboard, each key as warm as it is pressed.
--- @param drawing Drawing
--- @param ask Ask
--- @param facts Facts
function M.keyboard(drawing, ask, facts)
	local strokes = strokes_of(facts)
	local rows = by_row(strokes)
	local all = total(rows, 1, ROWS)
	local home = percent(Host.item(rows, HOME_ROW), all)
	Shapes.head(drawing, Host.text("widgets.keyboard"), Words.period(ask.days))
	local y = drawing.top + 60
	local home_name = Host.text("layout_analysis.metric.home_row")
	local title = Host.text("widgets.keyboard") .. ", " .. Words.period(ask.days)
	if all <= 0 then
		drawing.said = Words.said_list(title, Host.text("widgets.nothing_yet"))
	else
		drawing.said = Words.said_list(title, home_name .. " " .. percent_text(home))
	end
	if ask.rows == 2 then
		local foot = drawing.h - drawing.pad - drawing.small
		draw_board(drawing, ask, strokes, y, Host.divide(foot - 40 - y, BOARD_ROWS))
		local text = Host.text("widgets.nothing_yet")
		if all > 0 then text = home_name .. " " .. percent_text(home) end
		Shapes.write(drawing, drawing.pad, foot, drawing.room, drawing.small, "muted", text, "start", false)
		return
	end
	local unit = Host.divide(drawing.room * KEY, BOARD_WIDE)
	draw_board(drawing, ask, strokes, y, unit)
	local fingers = by_finger(strokes)
	local left = percent(total(fingers, 1, HAND), total(fingers, 1, FINGERS))
	y = y + BOARD_ROWS * unit + 100
	draw_balance(drawing, ask, left, y, 220, Host.text("widgets.hand_left") .. " ", Host.text("widgets.hand_right") .. " ")
	y = y + 580
	draw_rows(drawing, rows, y, Host.divide(drawing.h - drawing.pad + 60 - y, ROWS))
	if all > 0 then drawing.said = drawing.said .. " " .. said_hands(left) .. "." end
end

--- The share of each hand, and of each finger where there is room.
--- @param drawing Drawing
--- @param ask Ask
--- @param facts Facts
function M.hands(drawing, ask, facts)
	local fingers = by_finger(strokes_of(facts))
	local left = percent(total(fingers, 1, HAND), total(fingers, 1, FINGERS))
	local period = NO_TEXT
	if ask.columns > 2 then period = Words.period(ask.days) end
	Shapes.head(drawing, Host.text("widgets.hands"), period)
	drawing.said = Words.said_list(Host.text("widgets.hands") .. ", " .. Words.period(ask.days), said_hands(left))
	if ask.columns == 2 then
		draw_balance(drawing, ask, left, drawing.top, 250, Host.text("ui_typing.finger.hand_l") .. " ",
			Host.text("ui_typing.finger.hand_r") .. " ")
	else
		draw_balance(drawing, ask, left, drawing.top + 40, 230, Host.text("widgets.hand_left") .. " ",
			Host.text("widgets.hand_right") .. " ")
	end
	if ask.rows == 1 then return end
	local y = drawing.top + 540
	draw_fingers(drawing, ask, fingers, y, drawing.h - drawing.pad - y)
	if left < 0 then return end
	local names = finger_names()
	local all = total(fingers, 1, FINGERS)
	local parts = {} --- @type list<string>
	for i = 1, FINGERS do
		if Host.item(fingers, i) > 0 then Host.add(parts, Host.item(names, i) .. " " .. percent_text(percent(Host.item(fingers, i), all))) end
	end
	drawing.said = drawing.said .. " " .. Host.join(parts, ", ") .. "."
end

--- What each key types, the row where the fingers rest in bold. The sentence reads the
--- letters row by row.
--- @param drawing Drawing
--- @param ask Ask
--- @param facts Facts
function M.layout(drawing, ask, facts)
	local title = Host.text("widgets.layout")
	local typed = {} --- @type map<string, list<string>>
	for _, line in ipairs(facts.letters) do
		local parts = Host.split(line, " ")
		typed[Host.item(parts, 1)] = parts
	end
	Shapes.head(drawing, title, NO_TEXT)
	local y = drawing.top + 60
	local unit = Host.divide(drawing.h - drawing.pad - y, BOARD_ROWS)
	local widest = Host.divide(drawing.room * KEY, BOARD_WIDE)
	if unit > widest then unit = widest end
	local strokes = strokes_of(facts)
	for _, stroke in ipairs(strokes) do
		if stroke.row > 0 then
			local letter = NO_TEXT
			local parts = typed[stroke.code]
			if parts ~= nil then letter = Host.item(parts, 2) end
			draw_key(drawing, ask, stroke, y, unit, "track", letter)
			if stroke.code == "KeyF" or stroke.code == "KeyJ" then draw_mark(drawing, ask, stroke, y, unit) end
		end
	end
	if #facts.letters == 0 then
		drawing.said = Words.said_list(title, Host.text("widgets.layout_unknown"))
		return
	end
	local names = row_names()
	local said = {} --- @type list<string>
	for row = 1, ROWS do
		local letters = {} --- @type list<string>
		for _, stroke in ipairs(strokes) do
			local parts = typed[stroke.code]
			if stroke.row == row and parts ~= nil then Host.add(letters, Host.item(parts, 2)) end
		end
		if #letters > 0 then Host.add(said, Host.item(names, row) .. " " .. Host.join(letters, " ")) end
	end
	drawing.said = Words.said_list(title, Host.join(said, ", "))
end

return M
