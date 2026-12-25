--- tests/unit/core/ui/tooltip_behaviour/surface/test_caret_follow_moves.lua

--- ==============================================================================
--- MODULE: Tooltip Caret Follow Move Contract
--- DESCRIPTION:
--- Drives core.ui.ui.tooltip.caret_follow against recorded canvases and ports:
--- which canvas moves where, what follow() answers, and when the caret observer
--- is started, stopped and left idle.
---
--- WHY:
--- test_caret_follow.lua proves the journey through the real renderer. The cases
--- it cannot reach are here: a missing canvas, a native move that raises, the
--- two canvases at once, and each refusal of a foreign or silent application.
--- ==============================================================================

local helpers = require("tests.helpers")

local MODULE = "core.ui.ui.tooltip.caret_follow"
local OWNERS = {
	MODULE, "core.logger.engine.logger", "core.ui.ui.tooltip.config",
	"onboarding.adapters.accessibility_permission", "core.ui.adapters.ax_caret",
	"core.ui.adapters.ax_caret_observer",
}
local PID = 41
local MAX_CARET_HEIGHT = 77
local ANCHOR = { x = 100, y = 200, h = 18, type = "caret" }
local FIELD = { name = "field" }
local STANDARD = { size = { w = 30, h = 10 }, screen = { x = 0, y = 0, w = 900, h = 600 } }
local STACKED = { size = { w = 50, h = 40 }, screen = { x = 5, y = 6, w = 800, h = 500 } }

--- Runs a scenario with a fresh module over recording ports.
--- @param callback function Receives the scenario world.
local function with_world(callback)
	helpers.with_fresh_modules(OWNERS, function()
		local world = { calls = {}, errors = {}, front = PID, askable = true, anchor = ANCHOR }
		local function note(...) world.calls[#world.calls + 1] = { ... } end
		local logger = helpers.make_logger_stub()
		logger.error = function(tag, _, ...) world.errors[#world.errors + 1] = { tag, ... } end
		package.loaded["core.logger.engine.logger"] = logger
		package.loaded["core.ui.ui.tooltip.config"] = { layout = { max_caret_height = MAX_CARET_HEIGHT } }
		package.loaded["onboarding.adapters.accessibility_permission"] = {
			frontmost_pid = function() return world.front end,
			is_askable = function(pid) return pid == PID and world.askable end,
			mark_unanswered = function(pid) note("unanswered", pid) end,
		}
		package.loaded["core.ui.adapters.ax_caret"] = {
			of_element = function(pid, element, height)
				note("read", pid, element, height)
				return world.anchor, world.unanswered
			end,
		}
		package.loaded["core.ui.adapters.ax_caret_observer"] = {
			watch = function(pid, element, callback_fn) note("watch", pid, element, callback_fn) end,
			stop = function() note("stop") end,
			idle = function() note("idle") end,
		}
		local function canvas(name)
			return { topLeft = function(_, point)
				if world.raise == name then error("native refusal") end
				note(name, point.x, point.y)
			end }
		end
		world.renderer = {
			canvas = canvas("standard"),
			stacked_canvas = canvas("stacked"),
			-- The answer carries every argument, so a wrong one shows in the move.
			compute_position = function(anchor, size, screen)
				return { x = anchor.x + size.w, y = anchor.y + size.h + screen.x }
			end,
			position_below_stack = function(below, size, screen)
				return { x = below.x + below.w * 10 + size.w, y = below.y + below.h * 10 + size.h + screen.w }
			end,
		}
		world.follow = require(MODULE)
		world.follow.attach(world.renderer)
		callback(world)
	end)
end

--- Places the named canvases, then forgets what placing them recorded.
local function place(world, spec)
	if spec.stacked then world.follow.note_placed("stacked", STACKED.size, STACKED.screen) end
	if spec.standard then world.follow.note_placed("standard", STANDARD.size, STANDARD.screen, spec.below) end
	world.calls = {}
end

local READ = { "read", PID, FIELD, MAX_CARET_HEIGHT }

helpers.describe("tooltip caret follow: which canvas moves where", function()
	local cases = {
		{ name = "nothing on screen", place = {}, result = false, calls = {} },
		{ name = "the standard canvas alone", place = { standard = true }, result = true,
			calls = { READ, { "standard", 130, 210 } } },
		{ name = "the stacked canvas alone", place = { stacked = true }, result = true,
			calls = { READ, { "stacked", 150, 245 } } },
		{ name = "both, each at the caret", place = { stacked = true, standard = true }, result = true,
			calls = { READ, { "stacked", 150, 245 }, { "standard", 130, 210 } } },
		{ name = "both, a truthy but not true continuation flag", place = { stacked = true, standard = true, below = 1 },
			result = true, calls = { READ, { "stacked", 150, 245 }, { "standard", 130, 210 } } },
		{ name = "the standard canvas continues the rows", place = { stacked = true, standard = true, below = true },
			result = true, calls = { READ, { "stacked", 150, 245 }, { "standard", 680, 1555 } } },
		{ name = "a continuation whose rows are gone goes to the caret", place = { standard = true, below = true },
			result = true, calls = { READ, { "standard", 130, 210 } } },
		{ name = "no standard canvas", place = { standard = true }, missing = "canvas", result = false,
			calls = { READ } },
		{ name = "no stacked canvas", place = { stacked = true }, missing = "stacked_canvas", result = false,
			calls = { READ } },
		{ name = "the standard move raises", place = { standard = true }, raise = "standard", result = false,
			calls = { READ }, errors = 1 },
		{ name = "the standard move raises after the rows moved", place = { stacked = true, standard = true },
			raise = "standard", result = true, calls = { READ, { "stacked", 150, 245 } }, errors = 1 },
		{ name = "the rows' move raises and the standard canvas still moves", place = { stacked = true, standard = true },
			raise = "stacked", result = true, calls = { READ, { "standard", 130, 210 } }, errors = 1 },
	}

	for _, case in ipairs(cases) do
		helpers.it(case.name, function()
			with_world(function(world)
				place(world, case.place)
				if case.missing then world.renderer[case.missing] = nil end
				world.raise = case.raise
				helpers.assert_eq(world.follow.follow(PID, FIELD), case.result)
				helpers.assert_eq(world.calls, case.calls)
				helpers.assert_eq(#world.errors, case.errors or 0)
				if case.errors then
					helpers.assert_eq(world.errors[1][1], "tooltip_caret_follow")
					helpers.assert_contains(world.errors[1][2], "native refusal")
				end
			end)
		end)
	end
end)

helpers.describe("tooltip caret follow: whom it asks", function()
	local cases = {
		{ name = "another application is in front", front = 42, result = false, calls = {} },
		{ name = "the application is on its cooldown", askable = false, result = false, calls = {} },
		{ name = "the field has no caret", anchor = false, result = false, calls = { READ } },
		{ name = "the read is left unanswered", anchor = false, unanswered = true, result = false,
			calls = { READ, { "unanswered", PID }, { "stop" } } },
		{ name = "an answer comes with an unanswered attribute", unanswered = true, result = true,
			calls = { READ, { "unanswered", PID }, { "stop" }, { "standard", 130, 210 } } },
	}

	for _, case in ipairs(cases) do
		helpers.it(case.name, function()
			with_world(function(world)
				place(world, { standard = true })
				world.front = case.front or PID
				world.askable = case.askable ~= false
				if case.anchor == false then world.anchor = nil end
				world.unanswered = case.unanswered
				helpers.assert_eq(world.follow.follow(PID, FIELD), case.result)
				helpers.assert_eq(world.calls, case.calls)
			end)
		end)
	end
end)

helpers.describe("tooltip caret follow: the observer's life", function()
	helpers.it("watches the caret's field only when both its process and element are known", function()
		for _, case in ipairs({
			{ pid = PID, element = FIELD, watched = true },
			{ pid = PID, element = nil, watched = false },
			{ pid = nil, element = FIELD, watched = false },
			{ pid = nil, element = nil, watched = false },
		}) do
			with_world(function(world)
				world.follow.set_field(case.pid, case.element)
				world.follow.note_placed("standard", STANDARD.size, STANDARD.screen)
				helpers.assert_eq(world.calls,
					case.watched and { { "watch", PID, FIELD, world.follow.follow } } or {})
			end)
		end
	end)

	helpers.it("forgets a caret field once the next anchor is no caret", function()
		with_world(function(world)
			world.follow.set_field(PID, FIELD)
			world.follow.set_field(PID, nil)
			world.follow.note_placed("stacked", STACKED.size, STACKED.screen)
			helpers.assert_eq(world.calls, {})
		end)
	end)

	helpers.it("leaves the observer idle only when the last canvas leaves", function()
		for _, order in ipairs({ { "standard", "stacked" }, { "stacked", "standard" } }) do
			with_world(function(world)
				place(world, { standard = true, stacked = true })
				world.follow.note_removed(order[1])
				helpers.assert_eq(world.calls, {}, "one canvas is still on screen")
				world.follow.note_removed(order[2])
				helpers.assert_eq(world.calls, { { "idle" } })
				helpers.assert_eq(world.follow.follow(PID, FIELD), false)
				helpers.assert_eq(world.calls, { { "idle" } }, "nothing is read for no canvas")
			end)
		end
	end)
end)

return true
