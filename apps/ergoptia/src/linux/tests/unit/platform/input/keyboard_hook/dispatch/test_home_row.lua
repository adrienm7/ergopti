--- tests/unit/platform/input/keyboard_hook/dispatch/test_home_row.lua

--- ==============================================================================
--- MODULE: Home Row Modifiers In The Keyboard Hook Tests
--- DESCRIPTION:
--- The home row stage inside a running capture: which keys reach it, the time and
--- the keyboard a waiting key keeps, what the mouse and the tap-hold engine tell
--- it, and what a stop lets go of.
--- ==============================================================================

local helpers = require("tests.helpers")
local Dispatch = require("tests.support.platform.input.keyboard_hook.keyboard_hook_dispatch_fixture")
local Engines = require("tests.support.platform.input.keyboard_hook.keyboard_hook_dispatch_engine")

local assert_eq = helpers.assert_eq
local A, S, B, CTRL, SHIFT, ESCAPE = 30, 31, 48, 29, 42, 1
local LEFT, TOUCH, VOLUME_UP, WHEEL, MOVE = 0x110, 0x14a, 115, 8, 0
local EV_KEY, EV_REL = Dispatch.EV_KEY, Dispatch.EV_REL
local HOLD_MS, LONE_TAP_MS = 200, 400
local HOLDS_CTRL = { A .. ":1", A .. ":0" }

--- A is Ctrl while held, and types « a » when nothing used it.
local function settings(changes)
	local wanted = { keys = { [A] = "ctrl" }, hands = {}, flow = {}, modifiers = { [SHIFT] = true }, escape = ESCAPE,
		tap_hold = true, opposite_hand = false, hold_ms = HOLD_MS, prior_idle_ms = 0, quick_tap_ms = 0,
		lone_tap_ms = LONE_TAP_MS }
	for name, value in pairs(changes or {}) do wanted[name] = value end
	return wanted
end

--- Runs a capture whose home row is on; `s.at(ms)` moves its clock and `s.why` lists the decisions.
local function home_row(options, body)
	Dispatch.session(options, function(s)
		s.why = {}
		function s.at(ms) s.now = ms end
		s.hook.set_home_row(settings(options and options.home_row), function(key, became, why, waited_ms)
			s.why[#s.why + 1] = { key, became, why, waited_ms }
		end)
		body(s)
	end)
end

helpers.describe("home row in the hook: a letter", function()
	helpers.it("waits, then reaches the desktop and the callbacks as one key", function()
		home_row(nil, function(s)
			s.type({ A, 1 })
			assert_eq({ s.written(), #s.physical, s.first(s.chars) }, { {}, 0, {} }, "nobody knows of it yet")
			s.at(1050)
			s.type({ A, 0 })
			assert_eq({ s.written(), s.first(s.chars) }, { HOLDS_CTRL, { "a" } })
			assert_eq(#s.physical, 2)
			assert_eq(s.why, { { A, "letter", "released_first", 50 } })
		end)
	end)

	helpers.it("becomes its modifier when time alone passes", function()
		home_row(nil, function(s)
			s.type({ A, 1 })
			s.at(1000 + HOLD_MS - 1)
			s.hook.pump()
			assert_eq(s.written(), {})
			s.at(1000 + HOLD_MS)
			s.hook.pump()
			assert_eq({ s.written(), s.hook.held_modifiers().ctrl ~= nil }, { { CTRL .. ":1" }, true })
			s.type({ B, 1 }, { B, 0 }, { A, 0 })
			assert_eq(s.written(2), { B .. ":1", B .. ":0", CTRL .. ":0" })
			assert_eq(s.first(s.chars), {}, "a shortcut types nothing")
		end)
	end)
end)

helpers.describe("home row in the hook: what a waiting letter keeps", function()
	helpers.it("is told the time the kernel gave, not when it was read", function()
		home_row(nil, function(s)
			s.type({ A, 1, 5000000 }, { B, 1, 5150000 }, { A, 0, 5190000 })
			assert_eq(s.why, { { A, "letter", "released_first", 190 } })
		end)
	end)

	helpers.it("reaches the tap-hold engine with the time it was struck", function()
		local seen = {}
		local engine = Engines.new({ process = function(_, code, value, at_ms) seen[#seen + 1] = { code, value, at_ms } end })
		home_row({ engine = engine }, function(s)
			s.type({ A, 1 })
			s.at(1050)
			s.type({ A, 0 })
			assert_eq(seen, { { A, 1, 1000 }, { A, 0, 1050 } })
		end)
	end)

	helpers.it("keeps its keyboard while it waits, whichever comes next", function()
		home_row({ keyboards = { Dispatch.KEYBOARD, Dispatch.SECOND } }, function(s)
			s.type({ A, 1 })
			s.queue(Dispatch.SECOND_SLOT, { EV_KEY, B, 1 })
			s.hook.pump()
			assert_eq(s.written(), {})
			s.type({ A, 0 })
			assert(s.physical[1][5]:find(Dispatch.KEYBOARD, 1, true), "the letter: " .. s.physical[1][5])
			assert(s.physical[2][5]:find(Dispatch.SECOND, 1, true), "the next key: " .. s.physical[2][5])
		end)
	end)

	helpers.it("has its origin kept while it waits, and let go after", function()
		local held = {}
		home_row(nil, function(s)
			s.on.reader.retain_event = function(_, receipt, keep) held[#held + 1] = { type(receipt), keep } end
			s.type({ A, 1 })
			assert_eq(held, { { "table", true } })
			s.type({ A, 0 })
			assert_eq(held[#held], { "table", false })
			held = {}
			s.type({ B, 1 })
			assert_eq(held, { { "table", false } }, "an ordinary key is not kept")
		end)
	end)

	helpers.it("is an ordinary key of a capture that only looks", function()
		home_row({ observe = true }, function(s)
			s.type({ A, 1 })
			assert_eq({ #s.physical, s.why }, { 1, {} })
		end)
	end)

	helpers.it("is an ordinary key once the setting is off", function()
		home_row(nil, function(s)
			s.hook.set_home_row(nil)
			s.type({ A, 1 })
			assert_eq(s.written(), { A .. ":1" })
		end)
	end)
end)

helpers.describe("home row in the hook: what decides besides the letters", function()
	helpers.it("a real modifier held makes the letter a letter", function()
		home_row(nil, function(s)
			s.type({ SHIFT, 1 }, { A, 1 })
			assert_eq({ s.written(), s.why }, { { SHIFT .. ":1", A .. ":1" }, { { A, "letter", "modifier_held", 0 } } })
		end)
	end)

	helpers.it("so does a key the engine has not decided", function()
		local engine = Engines.new(nil, { undecided = {} })
		home_row({ engine = engine }, function(s)
			s.type({ A, 1 })
			assert_eq(s.why, { { A, "letter", "modifier_held", 0 } })
			s.type({ A, 0 })
			engine.undecided = nil
			s.type({ A, 1 })
			assert_eq(#s.why, 1, "it waits")
		end)
	end)

	helpers.it("a layer makes it an ordinary key", function()
		for depth, waits in pairs({ [0] = true, [1] = false, [2] = false }) do
			home_row({ engine = Engines.new(nil, { layer_depth = depth }) }, function(s)
				s.type({ A, 1 })
				assert_eq({ s.written(), s.why }, { waits and {} or { A .. ":1" }, {} }, "depth " .. depth)
			end)
		end
	end)

	helpers.it("the engine's own name for a key counts", function()
		local engine = Engines.new(nil, { key_code = function(_, code, source)
			assert(source == Dispatch.KEYBOARD, "asked for its keyboard")
			return code + 1000
		end })
		home_row({ engine = engine }, function(s)
			s.type({ A, 1 })
			assert_eq(s.written(), { A .. ":1" }, "a key its keyboard sets apart is no home row key")
		end)
	end)

	helpers.it("the engine is told the time before the letter is kept", function()
		local ticks = {}
		home_row({ engine = Engines.new({ tick = function(_, at_ms) ticks[#ticks + 1] = at_ms; return {} end }) }, function(s)
			ticks = {}
			s.type({ A, 1, 7000000 })
			assert_eq(ticks[1], 7000)
		end)
	end)
end)

helpers.describe("home row in the hook: the mouse", function()
	--- What is written at the release of a modifier after some events of the mouse.
	local function after(events, options)
		local written
		options = options or {}
		options.pointers, options.start = { Dispatch.MOUSE }, { onClick = true }
		home_row(options, function(s)
			s.type({ A, 1 })
			s.at(1000 + HOLD_MS)
			s.hook.pump()
			s.mouse((table.unpack or unpack)(events))
			local from = #s.wire + 1
			s.type({ A, 0 })
			written = s.written(from)
		end)
		return written
	end
	local USED, UNUSED = { CTRL .. ":0" }, { CTRL .. ":0", A .. ":1", A .. ":0" }

	helpers.it("a click, the wheel or a key of the mouse uses the modifier", function()
		assert_eq(after({ { EV_KEY, LEFT, 1 }, { EV_KEY, LEFT, 0 } }), USED, "a click")
		assert_eq(after({ { EV_REL, WHEEL, 1 } }), USED, "the wheel")
		assert_eq(after({ { EV_KEY, VOLUME_UP, 1 }, { EV_KEY, VOLUME_UP, 0 } }), USED, "a key of the mouse")
		assert_eq(after({ { EV_REL, WHEEL, 1 } }, { engine = Engines.new() }), USED, "with a tap-hold engine too")
	end)

	helpers.it("moving it or touching the pad does not", function()
		assert_eq(after({ { EV_REL, MOVE, 5 } }), UNUSED)
		assert_eq(after({ { EV_KEY, TOUCH, 1 }, { EV_KEY, TOUCH, 0 } }), UNUSED)
	end)
end)

helpers.describe("home row in the hook: letting go", function()
	helpers.it("types what waits and lifts what is held when the engine's keys are released", function()
		home_row({ home_row = { keys = { [A] = "ctrl", [S] = "shift" } } }, function(s)
			s.type({ A, 1 })
			s.at(1000 + HOLD_MS)
			s.hook.pump()
			s.type({ S, 1 })
			assert_eq(s.written(), { CTRL .. ":1" })
			s.hook.release_remapped()
			assert_eq(s.written(2), { S .. ":1", CTRL .. ":0" })
		end)
	end)

	helpers.it("says how long the letter had waited", function()
		home_row(nil, function(s)
			s.type({ A, 1 })
			s.at(1070)
			s.hook.release_remapped()
			assert_eq({ #s.why, s.why[1][1], s.why[1][2], s.why[1][4] }, { 1, A, "letter", 70 })
		end)
	end)

	helpers.it("types nothing late when the capture stops", function()
		home_row(nil, function(s)
			s.type({ A, 1 })
			s.at(1000 + HOLD_MS)
			s.hook.pump()
			s.hook.stop()
			assert_eq(s.written(2), { CTRL .. ":0" })
		end)
	end)

	helpers.it("a letter that ends the capture is the last one", function()
		local options = { start = { onPhysical = function(code)
			if code == A then package.loaded["platform.input.keyboard_hook"].stop() end
		end } }
		home_row(options, function(s)
			s.type({ A, 1 }, { B, 1 }, { A, 0 })
			assert_eq(s.hook.isRunning(), false)
			for _, call in ipairs(s.physical) do assert(call[1] ~= B, "nothing follows the stop") end
		end)
	end)
end)
