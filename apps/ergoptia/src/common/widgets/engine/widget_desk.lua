--- common/widgets/engine/widget_desk.lua

--- ==============================================================================
--- MODULE: Desktop Widgets, Their Desk
--- DESCRIPTION:
--- Keeps the widgets on the desktop of macOS and Linux: reads the statistics for them,
--- hands each drawing to the system's painter, follows the mouse and the screens, and
--- writes where they are. Windows does the same in widgets/ui/desk.ahk, with
--- the same decisions, which are all in the engine the two share.
---
--- FEATURES & RATIONALE:
--- 1. Nothing runs for a user without a widget: the first question of a tick is
---    whether there is one.
--- 2. A window is painted again only when its drawing, its colors or its place changed.
--- 3. A widget whose window fails is left out until the next change and said once in the
---    log; the others stay, and nothing here is on the way of a key.
--- 4. The places are kept as they were asked. A screen that is unplugged sends its
---    widgets to another one, and they are back when it is.
--- ==============================================================================

local M = {}

local Board = require("widgets.engine.widget_board")
local Catalogue = require("widgets.engine.widget_catalogue")
local Choices = require("widgets.engine.widget_choices")
local Facts = require("widgets.engine.widget_facts")
local Host = require("widgets.engine.widget_host")
local Json = require("core.text.engine.json")
local Logger = require("core.logger.engine.shim")
local Owner = require("widgets.engine.widget_owner")
local Page = require("widgets.engine.widget_page")
local Shapes = require("widgets.engine.widget_shapes")
local Queries = require("metrics.engine.queries")

local LOG = "metrics.widgets"

local Desk = {}
Desk.__index = Desk

--- A stored shortcut as the keyboard names it: « cmd+shift+c » is « Cmd + Maj + C ».
--- @param stored string
--- @param platform string "macos" or "linux".
--- @param translate function (key) -> text of the interface.
--- @return string
function M.shortcut_label(stored, platform, translate)
	local KeyNames = require("platform.input.keycodes.key_names")
	local parts = {}
	-- The key of « ctrl++ » is the sign that separates the others.
	for part in stored:gsub("%+%+$", "+plus"):gmatch("[^+%s]+") do
		if part == "plus" then parts[#parts + 1] = "+"
		elseif KeyNames.canonical(part) then parts[#parts + 1] = KeyNames.label(part, platform, translate)
		else parts[#parts + 1] = require("core.text.engine.unicode_case").upper(part) end
	end
	return table.concat(parts, " + ")
end





-- =====================================
-- =====================================
-- ======= 1/ Reading ==================
-- =====================================
-- =====================================

-- The query of each read (queries.sql).
local QUERIES = {
	days = "widget.days",
	hours = "widget.hours",
	applications = "widget.applications",
	shortcuts = "widget.shortcuts",
	words = "widget.words",
	strokes = "widget.strokes",
}

--- The query of a read.
--- @param need table { what, days }
--- @param today string YYYY-MM-DD.
--- @return string
function M.statement(need, today)
	local params = { today = today, days = need.days }
	if need.what == "days" then params.pause_ms = Catalogue.pause_ms() end
	if need.what == "applications" or need.what == "shortcuts" or need.what == "words" then params.most = Catalogue.ranks() end
	if need.what == "words" then params.shortest = Catalogue.shortest_word() end
	return Facts.statement(need.what, Queries.render(QUERIES[need.what], "native", params))
end

--- The rows of the answers, or nil when one of them is not readable.
--- @param answers table One JSON text for each query.
--- @return table|nil
function M.rows(answers)
	local out = {}
	for i, answer in ipairs(answers) do
		local read, rows = pcall(Json.decode, answer)
		if not read or type(rows) ~= "table" then return nil end
		out[i] = rows
	end
	return out
end

--- Reads what the widgets need, when it is time to.
function Desk:read(now)
	local ports = self.ports
	local today, weekday = ports.today()
	self.owner.stats.weekday = weekday
	local needs = Owner.due(self.owner, now, ports.typed(), today, ports.is_on(), self.timings.read_ms)
	if #needs == 0 then return end
	local statements = {}
	for i, need in ipairs(needs) do statements[i] = M.statement(need, today) end
	local owner = self.owner
	ports.query(statements, function(answers)
		local rows = answers and #answers == #statements and M.rows(answers)
		if rows then
			Owner.took(owner, rows)
		else
			Logger.warn(LOG, "The statistics could not be read for the widgets.")
			Owner.refused(owner)
		end
		self.reads = self.reads + 1
		self:draw()
		self:tell()
	end)
end

--- Asks what the keys type, for the widget that shows it alone, no more often than the
--- statistics are read: another layout may have been chosen since.
function Desk:look(now)
	if now < self.next_look or not Owner.shows_letters(self.owner) then return end
	self.next_look = now + self.timings.read_ms
	local typed = self.ports.letters()
	local letters = {}
	for _, key in ipairs(Catalogue.keys()) do
		local code = key:match("^%S+")
		local cell = typed[code]
		if type(cell) == "table" then cell = cell.dead end
		if cell and cell:find("%S") then letters[#letters + 1] = code .. " " .. cell end
	end
	self.owner.stats.letters = letters
end





-- =====================================
-- =====================================
-- ======= 2/ Showing ==================
-- =====================================
-- =====================================

--- Closes the windows of the widgets that are not in a set.
--- @param kept table<integer, boolean>
function Desk:close_others(kept)
	for id in pairs(self.shown) do
		if not kept[id] then
			self.shown[id] = nil
			self.ports.close(id)
		end
	end
end

--- Whether the language of the interface is written from right to left.
--- @return boolean
function Desk:is_mirrored()
	return Catalogue.is_mirrored(self.ports.language():lower():match("^%a+"))
end

--- Hands a widget to the painter, unless nothing of it changed.
--- @param widget table
--- @param screens table
function Desk:show(widget, screens)
	local appearance = self.appearance
	local drawing = Board.drawing(widget, self.owner.stats, self:is_mirrored())
	local area = Board.area(widget, screens)
	local ground = Board.ground(widget, appearance)
	local mark = table.concat({ Shapes.json(drawing), appearance, widget.hue, ground, area.x, area.y, area.w, area.h,
		tostring(widget.above), tostring(self.owner.board.locked), tostring(self.owner.board.discreet) }, "\n")
	if self.shown[widget.id] == mark then return end
	self.shown[widget.id] = mark
	local called, failure = pcall(self.ports.show, widget.id, { drawing = drawing, area = area, ground = ground,
		colors = Board.colors(widget, appearance), above = widget.above, locked = self.owner.board.locked,
		discreet = self.owner.board.discreet, zoom = area.w / drawing.w, grip = Catalogue.grip() })
	if not called then Logger.error(LOG, "The widget %s cannot be shown: %s.", widget.kind, tostring(failure)) end
end

--- What the widgets are drawn from, the live speed aside: draw_live follows it.
--- @param screens table
--- @return string
function Desk:source(screens)
	local owner = self.owner
	local parts = { self.reads, owner.stats.state, owner.stats.weekday, tostring(Owner.is_shown(owner)), self.appearance,
		self.ports.language(), Board.text(owner.board), table.concat(owner.stats.letters, "\n") }
	for _, screen in ipairs(screens) do
		local area = screen.area
		parts[#parts + 1] = table.concat({ screen.name, screen.zoom, area.x, area.y, area.w, area.h }, ",")
	end
	return table.concat(parts, "\n")
end

--- Shows every widget as it is now, or none when they are hidden. A turn after which
--- nothing changed computes no drawing.
function Desk:draw()
	local kept = {}
	local screens = self.ports.screens()
	local source = self:source(screens)
	if self.drawn == source then return end
	self.drawn = source
	if #screens > 0 and Owner.is_shown(self.owner) then
		for _, widget in ipairs(self.owner.board.widgets) do
			kept[widget.id] = true
			if self.held ~= widget.id then self:show(widget, screens) end
		end
	end
	self:close_others(kept)
end

--- Shows the live speed again, alone.
function Desk:draw_live()
	local speed = self.ports.live()
	if speed == self.owner.stats.live then return end
	self.owner.stats.live = speed
	local screens = self.ports.screens()
	if #screens == 0 or not Owner.is_shown(self.owner) then return end
	for _, widget in ipairs(self.owner.board.widgets) do
		if self.held ~= widget.id and Choices.kind(widget.kind).needs == "live" then self:show(widget, screens) end
	end
end

--- Whether anything has to run.
--- @return boolean
function Desk:is_needed()
	return Owner.is_needed(self.owner)
end

--- One turn: cheap unless something is due.
function Desk:tick()
	if not self:is_needed() then return end
	local now = self.ports.now_ms()
	if now >= self.next_live then
		self.next_live = now + self.timings.live_ms
		if Board.shows(self.owner.board, "live") then self:draw_live() end
	end
	if now < self.next_watch then return end
	self.next_watch = now + self.timings.watch_ms
	self.owner.is_shared = self.owner.board.discreet and self.ports.is_shared() == true
	self.appearance = self.ports.appearance()
	self:read(now)
	self:look(now)
	self:draw()
end





-- =====================================
-- =====================================
-- ======= 3/ What Is Asked ============
-- =====================================
-- =====================================

--- Writes the widgets and shows them as they are now.
--- @return boolean written
function Desk:keep()
	local text = Board.text(self.owner.board)
	local written = self.ports.write(text) == true
	if not written then Logger.error(LOG, "The widgets could not be written: they are lost when the program stops.") end
	self.next_watch, self.next_look = 0, 0
	if self:is_needed() then self:tick() else self:draw() end
	if self.told ~= self:ticks() then
		self.told = self:ticks()
		self.on_change()
	end
	return written
end

--- Puts other widgets in the place of the present ones.
--- @param text string What a file of widgets holds.
--- @return boolean written
function Desk:replace(text)
	local has_page = self.owner.has_page
	self.owner = Owner.fresh(text)
	self.owner.has_page = has_page
	local written = self:keep()
	self:tell()
	return written
end

--- Carries out what the page asked.
--- @param action string
--- @param id integer
--- @param field string
--- @param value string
--- @return string What happened, "" for nothing.
function Desk:act(action, id, field, value)
	if action == "enable" then
		self.ports.enable()
		self.next_watch = 0
		self:tick()
		return ""
	end
	local screens = self.ports.screens()
	if #screens == 0 then return "" end
	local done = Page.act(self.owner.board, action, id, field, value, screens)
	if done ~= "" and done ~= "full" then self:keep() end
	return done
end

--- Turns over a choice that holds for all the widgets.
--- @param field string "hidden" or "locked".
--- @return boolean Whether it holds now.
function Desk:toggle(field)
	local board = self.owner.board
	Board.set_all(board, field, board[field] and "0" or "1")
	self:keep()
	self:tell()
	return board[field]
end

--- Whether the widgets are kept where they are.
--- @return boolean
function Desk:is_locked()
	return self.owner.board.locked
end

--- What the menu ticks.
--- @return string
function Desk:ticks()
	return tostring(self:is_visible()) .. tostring(self:is_locked())
end

--- Says what the page brings under the eyes when it opens, or now when it is open.
--- @param target string "gallery", "settings", or the number of a widget.
function Desk:aim(target)
	self.target, self.aims = target, self.aims + 1
	self:tell()
end

--- Takes a widget away.
--- @param id integer
function Desk:remove(id)
	self:act("remove", id, "", "")
	self:tell()
end

--- Whether the user has widgets and lets them be seen.
--- @return boolean
function Desk:is_visible()
	return #self.owner.board.widgets > 0 and not self.owner.board.hidden
end

--- What the page draws.
--- @param session string
--- @param notice string
--- @return string JSON.
function Desk:state(session, notice)
	return Page.state(self.owner.board, self.owner.stats, self:is_mirrored(), session, notice)
end

--- Follows the page: told of each change while it is open.
--- @param tell function|nil
function Desk:follow(tell)
	self.page = tell
	self.owner.has_page = tell ~= nil
	self.next_watch, self.next_look = 0, 0
	self:tick()
end

--- Tells the page that something changed.
function Desk:tell()
	if self.page then self.page() end
end

--- Where a widget goes while the mouse moves it.
--- @param id integer
--- @param x integer
--- @param y integer
--- @return table|nil { x, y, w, h }
function Desk:moving(id, x, y)
	local widget = Board.find(self.owner.board, id)
	if not widget or self.owner.board.locked then return nil end
	self.held = id
	return Board.moving(self.owner.board, widget, math.floor(x), math.floor(y), self.ports.screens())
end

--- Keeps where the mouse left a widget.
--- @param id integer
--- @param x integer
--- @param y integer
function Desk:dropped(id, x, y)
	local at = self:moving(id, x, y)
	self.held = nil
	if not at then return end
	Board.dropped(Board.find(self.owner.board, id), at, self.ports.screens())
	self.shown[id], self.drawn = nil, nil
	self:keep()
end

--- Gives a widget the size its kind has that is the nearest to the one the mouse draws.
--- @param id integer
--- @param w integer
--- @param h integer
function Desk:stretched(id, w, h)
	local widget = Board.find(self.owner.board, id)
	if not widget or self.owner.board.locked then return end
	if Board.stretched(widget, math.floor(w), math.floor(h), self.ports.screens()) then
		self:keep()
		self:tell()
	end
end

--- @param ports table { read() -> text|nil what the file holds, write(text) -> boolean,
---   screens() -> list of { name, area, zoom }, show(id, spec), close(id), appearance() -> "light"|"dark"|"contrast",
---   is_on() -> boolean, query(statements, done(answers|nil)), typed() -> integer, live() -> integer,
---   enable() turns the statistics on,
---   letters() -> KeyboardEvent.code -> text or { dead },
---   is_shared() -> boolean, language() -> string, now_ms() -> number, today() -> string, weekday,
---   text(key) -> text of the interface, shortcut(stored) -> text, application(stored) -> text }
--- @param timings table { read_ms, watch_ms, live_ms }
--- @param on_change function Called when the menu has another tick to draw.
--- @return table desk
function M.new(ports, timings, on_change)
	for _, name in ipairs(Catalogue.ports()) do
		if type(ports[name]) ~= "function" then error("the desk of the widgets needs the port " .. name, 2) end
	end
	Host.set_texts(ports.text)
	Host.set_system(ports.shortcut, ports.application)
	local desk = setmetatable({ ports = ports, timings = timings, on_change = on_change, owner = Owner.fresh(ports.read() or ""),
		shown = {}, drawn = nil, reads = 0, target = "", aims = 0, appearance = "light", next_watch = 0, next_look = 0, next_live = 0 }, Desk)
	desk.told = desk:ticks()
	return desk
end

return M
