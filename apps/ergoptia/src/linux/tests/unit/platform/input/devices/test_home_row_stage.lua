--- tests/unit/platform/input/devices/test_home_row_stage.lua

--- ==============================================================================
--- MODULE: Home Row Stage Tests
--- DESCRIPTION:
--- What the stage does between the keyboard and the shared home row machine: the
--- keys it keeps and gives back, each from its own keyboard and with its own time,
--- the modifiers it sends, and what a replaced machine leaves behind.
--- ==============================================================================

local helpers = require("tests.helpers")
local Codes = require("platform.input.evdev_codes")
local InputEvent = require("platform.input.event")

local UP, DOWN, REPEAT = InputEvent.VALUE_UP, InputEvent.VALUE_DOWN, InputEvent.VALUE_REPEAT
local A, S, D, F, X = 30, 31, 32, 33, 45
local HOLD_MS, LONE_TAP_MS = 200, 300
local MODIFIERS = { [A] = "ctrl", [S] = "alt", [D] = "super", [F] = "shift" }
local KEYBOARD = "/dev/input/first"

--- A stage whose hook writes down what reaches it.
--- @param options table|nil { settings = table changes, layer_active, modifier_held, on_dispatch }
--- @return table world { stage, sent, retained, take(code, value, at_ms, source) }
local function new_stage(options)
	options = options or {}
	local world = { stage = helpers.fresh_module("platform.input.home_row_stage"), sent = {}, retained = {}, traces = {}, now = 0 }
	world.hook = {
		dispatch = function(event, source)
			world.sent[#world.sent + 1] = { event = event, code = event.code, value = event.value, source = source,
				struck_at = world.stage.struck_at(event) }
			if options.on_dispatch then options.on_dispatch(world, event) end
		end,
		layer_active = options.layer_active or function() return false end,
		modifier_held = options.modifier_held or function() return false end,
		now_ms = function() return world.now end,
		retain = function(event, held) world.retained[#world.retained + 1] = { event.code, event.value, held } end,
		trace = function(key, became) world.traces[#world.traces + 1] = { key, became } end,
	}
	world.settings = { keys = MODIFIERS, hands = {}, flow = {}, modifiers = {}, escape = 1, tap_hold = true,
		opposite_hand = false, hold_ms = HOLD_MS, prior_idle_ms = 0, quick_tap_ms = 0, lone_tap_ms = 0 }
	for name, value in pairs(options.settings or {}) do world.settings[name] = value end
	world.stage.set(world.settings, world.hook)
	function world.take(code, value, at_ms, source)
		world.now = at_ms
		local event = { type = InputEvent.EV_KEY, code = code, value = value, seconds = 7 }
		return world.stage.take(event, source or KEYBOARD, at_ms, code), event
	end
	--- What was sent since the last question, as code and value.
	function world.keys()
		local keys = {}
		for index, row in ipairs(world.sent) do keys[index] = { row.code, row.value } end
		world.sent = {}
		return keys
	end
	return world
end

helpers.describe("home row stage: a letter", function()
	helpers.it("is kept until it is decided, then sent as the event it was", function()
		local world = new_stage()
		local taken, down = world.take(A, DOWN, 10)
		helpers.assert_eq({ taken, #world.sent }, { true, 0 })
		helpers.assert_eq(world.retained, { { A, DOWN, true } }, "its origin must stay provable while it waits")
		helpers.assert_nil(world.stage.struck_at(down), "it has not left yet")
		local _, up = world.take(A, UP, 60, "/dev/input/second")
		helpers.assert_eq({ rawequal(world.sent[1].event, down), rawequal(world.sent[2].event, up), #world.sent }, { true, true, 2 })
		helpers.assert_eq({ world.sent[1].source, world.sent[2].source }, { KEYBOARD, "/dev/input/second" })
		helpers.assert_eq({ world.sent[1].struck_at, world.sent[2].struck_at }, { 10, 60 }, "struck then, not now")
		helpers.assert_eq({ world.retained[3], world.retained[4] }, { { A, DOWN, false }, { A, UP, false } })
		helpers.assert_eq(world.stage.take(down, KEYBOARD, 99, A), false, "the hook does not offer it again")
		helpers.assert_eq(world.stage.take(up, KEYBOARD, 99, A), false)
		helpers.assert_eq(#world.sent, 2)
	end)

	helpers.it("typed whole gets a release of its own, a copy at the time of its press", function()
		local world = new_stage({ settings = { lone_tap_ms = LONE_TAP_MS } })
		local _, down = world.take(A, DOWN, 10)
		world.stage.tick(10 + HOLD_MS)
		helpers.assert_eq(world.keys(), { { Codes.KEY_LEFTCTRL, DOWN } })
		world.take(A, UP, 250)
		local release = world.sent[3]
		helpers.assert_eq(rawequal(world.sent[2].event, down), true)
		helpers.assert_eq(rawequal(release.event, down), false)
		helpers.assert_eq(release.event, { type = InputEvent.EV_KEY, code = A, value = UP, seconds = 7 })
		helpers.assert_eq({ down.value, release.struck_at, release.source }, { DOWN, 10, KEYBOARD })
		helpers.assert_eq(world.retained[#world.retained], { A, UP, false })
		helpers.assert_eq(world.stage.take(release.event, KEYBOARD, 99, A), false)
	end)

	helpers.it("is forgotten once it is typed", function()
		local world = new_stage()
		local seen = setmetatable({}, { __mode = "k" })
		seen[select(2, world.take(A, DOWN, 10))] = true
		seen[select(2, world.take(A, UP, 60))] = true
		world.sent = {}
		collectgarbage(); collectgarbage()
		helpers.assert_nil(next(seen), "a keyboard sends events all day long")
	end)

	helpers.it("no home row key passes on, and nothing keeps its origin", function()
		local world = new_stage()
		local taken, event = world.take(X, DOWN, 10)
		helpers.assert_eq({ taken, #world.sent }, { false, 0 })
		helpers.assert_eq(world.retained, { { X, DOWN, false } })
		helpers.assert_nil(world.stage.struck_at(event))
	end)

	helpers.it("behind a letter that waits, any key waits too", function()
		local world = new_stage()
		world.take(A, DOWN, 10)
		helpers.assert_eq((world.take(X, DOWN, 20)), true)
		helpers.assert_eq(world.retained[2], { X, DOWN, true })
		world.stage.tick(10 + HOLD_MS - 1)
		helpers.assert_eq(world.keys(), {})
		world.stage.tick(10 + HOLD_MS)
		helpers.assert_eq(world.keys(), { { Codes.KEY_LEFTCTRL, DOWN }, { X, DOWN } })
	end)
end)

helpers.describe("home row stage: a modifier", function()
	helpers.it("is the left one, sent as an output of the driver", function()
		for code, expected in pairs({ [A] = Codes.KEY_LEFTCTRL, [S] = Codes.KEY_LEFTALT, [D] = Codes.KEY_LEFTMETA,
			[F] = Codes.KEY_LEFTSHIFT }) do
			local world = new_stage()
			world.take(code, DOWN, 0)
			world.stage.tick(HOLD_MS)
			helpers.assert_eq(world.sent[1].event,
				{ type = InputEvent.EV_KEY, code = expected, value = DOWN, remapped = true, holder = "home_row" })
			helpers.assert_nil(world.sent[1].source, "no keyboard typed it")
		end
	end)

	helpers.it("opens no menu when nothing used it", function()
		local MASK = Codes.KEY_F24
		for code, case in pairs({ [S] = { Codes.KEY_LEFTALT, true }, [D] = { Codes.KEY_LEFTMETA, true },
			[A] = { Codes.KEY_LEFTCTRL }, [F] = { Codes.KEY_LEFTSHIFT } }) do
			local world = new_stage()
			world.take(code, DOWN, 0)
			world.stage.tick(HOLD_MS)
			world.keys()
			world.take(code, UP, 900)
			helpers.assert_eq(world.keys(), case[2] and { { MASK, DOWN }, { MASK, UP }, { case[1], UP } } or { { case[1], UP } })
		end
	end)

	helpers.it("a click used needs no mask, and is no letter", function()
		local world = new_stage({ settings = { lone_tap_ms = LONE_TAP_MS } })
		world.take(S, DOWN, 0)
		world.stage.tick(HOLD_MS)
		world.keys()
		world.stage.pointer()
		world.take(S, UP, 210)
		helpers.assert_eq(world.keys(), { { Codes.KEY_LEFTALT, UP } })
	end)

	helpers.it("ends when its key is struck again without the release that was lost", function()
		local world = new_stage()
		world.take(A, DOWN, 0)
		world.stage.tick(HOLD_MS)
		world.keys()
		helpers.assert_eq((world.take(A, REPEAT, 300)), true, "a repeat is no new press")
		helpers.assert_eq(world.keys(), {})
		helpers.assert_eq((world.take(A, DOWN, 900)), true)
		helpers.assert_eq(world.keys(), { { Codes.KEY_LEFTCTRL, UP } })
		world.stage.tick(900 + HOLD_MS)
		helpers.assert_eq(world.keys(), { { Codes.KEY_LEFTCTRL, DOWN } }, "the new press is held in its turn")
	end)
end)

helpers.describe("home row stage: what the hook answers", function()
	helpers.it("a real modifier makes the letter a letter at once", function()
		local world = new_stage({ modifier_held = function() return true end })
		world.take(A, DOWN, 0)
		helpers.assert_eq(world.keys(), { { A, DOWN } })
		helpers.assert_eq(world.traces, { { A, "letter" } })
	end)

	helpers.it("a layer makes the letter an ordinary key", function()
		local world = new_stage({ layer_active = function() return true end })
		world.take(A, DOWN, 0)
		helpers.assert_eq(world.keys(), { { A, DOWN } })
		helpers.assert_eq(world.traces, {}, "nothing was decided")
	end)
end)

helpers.describe("home row stage: without a machine", function()
	helpers.it("takes nothing and has nothing to do", function()
		local stage = helpers.fresh_module("platform.input.home_row_stage")
		helpers.assert_eq(stage.active(), false)
		stage.release_all()
		stage.tick(1)
		stage.pointer()
		local world = new_stage()
		helpers.assert_eq(world.stage.active(), true)
		world.stage.set(nil, world.hook)
		helpers.assert_eq(world.stage.active(), false)
		helpers.assert_eq((world.take(A, DOWN, 0)), false)
		helpers.assert_eq({ world.sent, world.retained }, { {}, {} })
	end)

	helpers.it("a stop types what waits and lets go of what is held", function()
		local world = new_stage()
		world.take(A, DOWN, 0)
		world.stage.tick(HOLD_MS)
		world.take(S, DOWN, 300)
		world.keys()
		world.stage.release_all()
		helpers.assert_eq(world.keys(), { { S, DOWN }, { Codes.KEY_LEFTCTRL, UP } })
		helpers.assert_eq(world.stage.active(), true, "the setting is still on")
	end)

	helpers.it("a lock or a sleep lets go of what is held, and its finger is heard no more", function()
		local world, order = new_stage(), {}
		world.take(A, DOWN, 0)
		world.stage.tick(HOLD_MS)
		world.keys()
		local left = world.stage.on_session_left(function() order[#order + 1] = #world.sent end)
		helpers.assert_eq(world.keys(), {}, "nothing before the session ends")
		left()
		helpers.assert_eq({ world.keys(), order }, { { { Codes.KEY_LEFTCTRL, UP } }, { 0 } })
		helpers.assert_eq({ (world.take(A, REPEAT, 400)), (world.take(A, UP, 500)) }, { true, true })
		world.take(S, DOWN, 1000)
		world.take(S, UP, 1050)
		helpers.assert_eq(world.keys(), { { S, DOWN }, { S, UP } }, "the first letter of the password is itself")
	end)

	helpers.it("a replaced machine is gone before what it held comes out", function()
		local seen = {}
		local world = new_stage({ on_dispatch = function(world) seen[#seen + 1] = world.stage.active() end })
		world.take(A, DOWN, 0)
		world.stage.set(nil, world.hook)
		helpers.assert_eq({ world.keys(), seen }, { { { A, DOWN } }, { false } })
	end)

	helpers.it("the key of a replaced modifier stays silent until its release", function()
		for name, settings_after in pairs({ removed = false, replaced = true }) do
			local world = new_stage()
			world.take(A, DOWN, 0)
			world.stage.tick(HOLD_MS)
			world.stage.set(settings_after and world.settings or nil, world.hook)
			helpers.assert_eq(world.keys(), { { Codes.KEY_LEFTCTRL, DOWN }, { Codes.KEY_LEFTCTRL, UP } }, name)
			helpers.assert_eq(world.stage.active(), true, name .. ": a key is still down")
			for _, value in ipairs({ REPEAT, REPEAT, UP }) do helpers.assert_eq((world.take(A, value, 300)), true, name) end
			helpers.assert_eq({ world.keys(), world.stage.active() }, { {}, settings_after }, name)
		end
	end)

	helpers.it("a new press of such a key is a press again", function()
		local world = new_stage()
		world.take(A, DOWN, 0)
		world.stage.tick(HOLD_MS)
		world.stage.set(nil, world.hook)
		helpers.assert_eq((world.take(A, DOWN, 300)), false)
		helpers.assert_eq({ (world.take(A, UP, 310)), world.stage.active() }, { false, false })
	end)
end)
