--- common/tests/lua/metrics/widget_desk_contract.lua

--- The desk of the desktop widgets plays every story of
--- common/tests/corpus/metrics/widget_desk_vectors.json: what it reads, shows, closes,
--- writes and tells, turn after turn. The desk of Windows plays the same stories.
local Json = require("core.text.engine.json")
local Board = require("metrics.engine.view.widgets.widget_board")
local Desk = require("metrics.engine.view.widgets.widget_desk")
local Host = require("metrics.engine.view.widgets.widget_host")
local NativePath = require("core.fs.engine.native_path")
local shared = debug.getinfo(1, "S").source:gsub("^@", "")
for _ = 1, 4 do shared = assert(NativePath.dirname(shared)) end

local M = {}

--- What the system of a story does: every call of the desk is one line of the log.
local function system(story, document)
	local world = { log = {}, now = 0, env = {}, asked = nil }
	for name, value in pairs(document.env) do world.env[name] = value end
	local function note(text) world.log[#world.log + 1] = text end
	world.ports = {
		read = function() return story.start end,
		write = function() note("write") return world.env.writes end,
		screens = function()
			local out = {}
			for i, name in ipairs(world.env.screens) do
				local s = document.screens[name]
				out[i] = { name = name, zoom = s.zoom, area = { x = s.x, y = s.y, w = s.w, h = s.h } }
			end
			return out
		end,
		show = function(id, spec)
			note(("show %d at %d,%d,%d,%d %s %d%s%s"):format(id, spec.area.x, spec.area.y, spec.area.w, spec.area.h, spec.colors.ink,
				spec.ground, spec.above and " above" or "", spec.locked and " locked" or ""))
			if world.env.refused == id then error("no window") end
		end,
		close = function(id) note("close " .. id) end,
		appearance = function() return world.env.appearance end,
		is_on = function() return world.env.is_on end,
		enable = function()
			note("enable")
			world.env.is_on = true
		end,
		query = function(statements, done)
			local names = {}
			for i, statement in ipairs(statements) do names[i] = statement:match("%-%- (.-)\n") end
			note("query " .. table.concat(names, " "))
			world.asked = { count = #statements, done = done }
		end,
		typed = function() return world.env.typed end,
		live = function() return world.env.live end,
		letters = function() return { KeyA = world.env.letter, KeyQ = { dead = "^" }, KeyZ = " " } end,
		is_shared = function() return world.env.is_shared end,
		language = function() return world.env.language end,
		now_ms = function() return world.now end,
		today = function() return world.env.day, 4 end,
		text = function(key) return key end,
		shortcut = function(stored) return stored end,
		application = function(stored) return stored end,
	}
	return world
end

-- What each step of a story does, from its id and its two values; what it answers, if anything.
local STEPS = {
	tick = function(desk) desk:tick() end,
	toggle = function(desk, _, _, field) return tostring(desk:toggle(field)) end,
	take = function(desk, _, id) desk:remove(id) end,
	follow = function(desk, world) desk:follow(function() world.log[#world.log + 1] = "tell" end) end,
	leave = function(desk) desk:follow(nil) end,
	answer = function(_, world)
		local answers = {}
		for i = 1, world.asked.count do answers[i] = "[]" end
		world.asked.done(answers)
	end,
	fail = function(_, world) world.asked.done(nil) end,
	drag = function(desk, _, id, a, b)
		local at = desk:moving(id, tonumber(a), tonumber(b))
		return at and at.x .. "," .. at.y or ""
	end,
	drop = function(desk, _, id, a, b) desk:dropped(id, tonumber(a), tonumber(b)) end,
	stretch = function(desk, _, id, a, b) desk:stretched(id, tonumber(a), tonumber(b)) end,
}

--- Plays one step: what the mouse, the system or the page does.
local function play(desk, world, step)
	local id, a, b = step.id or 0, step.a or "", step.b or ""
	local known = STEPS[step.act]
	if known then return known(desk, world, id, a, b) or "" end
	return desk:act(step.act, id, a, b)
end

--- Plays a story and hands each step what it did.
--- @param story table
--- @param document table The whole file.
--- @param each function (index, step, log, answer, is_visible)
function M.play(story, document, each)
	local world = system(story, document)
	local statement = Desk.statement
	-- The queries have their own tests: here a name is enough.
	Desk.statement = function(need) return "-- " .. need.what .. ":" .. need.days .. "\n" end
	local desk = Desk.new(world.ports, document.timings, function() world.log[#world.log + 1] = "change" end)
	local ok, failure = pcall(function()
		for index, step in ipairs(story.steps) do
			world.log, world.now = {}, step.now or world.now
			for name, value in pairs(step.env or {}) do world.env[name] = value end
			local answer = play(desk, world, step)
			each(index, step, world.log, answer, desk:is_visible())
		end
	end)
	Desk.statement = statement
	if not ok then error(failure, 0) end
	return Board.text(desk.owner.board)
end

function M.document()
	local handle = assert(io.open(shared .. "/tests/corpus/metrics/widget_desk_vectors.json", "rb"))
	local text = handle:read("*a")
	handle:close()
	return Json.decode(text)
end

-- Each drawing asks for the texts of the interface: none is asked by a turn that computes nothing.
local function idle_turn(helpers, document)
	local asked = 0
	local world = system({ start = "ergopti-widgets\t1\t0\t0\t1\nspeed\tspeed\t2\t2\t7\t60\tblue\t100\t90\t0\tA\t1\t0\t12\t12\n" }, document)
	world.ports.text = function(key) asked = asked + 1 return key end
	local desk = Desk.new(world.ports, document.timings, function() end)
	desk:tick()
	world.asked.done({ "[]" })
	helpers.assert_true(asked > 0, "the first turn draws")
	asked, world.now = 0, document.timings.watch_ms
	desk:tick()
	helpers.assert_eq(asked, 0, "nothing changed, nothing is computed")
	world.env.appearance, world.now = "contrast", 2 * document.timings.watch_ms
	desk:tick()
	helpers.assert_true(asked > 0, "another appearance is drawn")
	Host.set_texts(nil)
end

--- @param helpers table The driver's test helpers.
function M.run(helpers)
	helpers.describe("the desk of the desktop widgets", function()
		local document = M.document()
		helpers.it("computes no drawing in a turn after which nothing changed", function() idle_turn(helpers, document) end)
		for _, story in ipairs(document.stories) do
			helpers.it(story.name, function()
				local played = 0
				local text = M.play(story, document, function(index, step, log, answer, is_visible)
					local name = story.name .. ", step " .. index
					helpers.assert_eq(table.concat(log, "\n"), table.concat(step.log, "\n"), name)
					helpers.assert_eq(answer, step.answer, name)
					helpers.assert_eq(is_visible, step.is_visible, name)
					played = played + 1
				end)
				helpers.assert_eq(played, #story.steps)
				helpers.assert_eq(text, story.text)
				Host.set_texts(nil)
			end)
		end
	end)
end

return M
