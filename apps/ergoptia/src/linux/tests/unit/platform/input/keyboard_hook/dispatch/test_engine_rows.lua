--- tests/unit/platform/input/keyboard_hook/dispatch/test_engine_rows.lua

--- ==============================================================================
--- MODULE: The Keys A Tap-Hold Engine Gives Back
--- DESCRIPTION:
--- Each grabbed key goes to the installed engine, which answers with the keys to
--- write instead. The hook writes them in order, runs an action in its place,
--- opens and closes the engine's delivery around them, and stops there when the
--- engine or the capture changed meanwhile. A key pressed before the engine came
--- or after it left ends as it began.
--- ==============================================================================

local helpers = require("tests.helpers")
local Dispatch = require("tests.support.platform.input.keyboard_hook.keyboard_hook_dispatch_fixture")
local Engines = require("tests.support.platform.input.keyboard_hook.keyboard_hook_dispatch_engine")

local assert_eq = helpers.assert_eq
local KEY_A, KEY_S, KEY_B, CTRL = 30, 31, 48, 29
local BOTH = { Dispatch.KEYBOARD, Dispatch.SECOND }
local PLAIN = { has_combinations = false }

--- An engine whose press of A gives `rows` and `tap`; every other key passes.
local function giving(rows, tap, answers, fields)
	answers = answers or {}
	answers.process = function(_, code, value)
		if code ~= KEY_A then return nil end
		if value ~= 1 then return {} end
		return rows, tap, "source key"
	end
	return Engines.new(answers, fields or PLAIN)
end

local function press_a(engine, options)
	options = options or {}
	local seen = { taps = {} }
	Dispatch.session({ engine = engine, start = options.start, on_tap = not options.no_tap and function(action, binding)
		seen.taps[#seen.taps + 1] = action .. "/" .. tostring(binding)
		if options.on_tap then options.on_tap(seen.s) end
	end or nil }, function(s)
		seen.s = s
		if options.before then options.before(s) end
		s.type({ KEY_A, 1 })
		seen.wire, seen.running, seen.engine = s.written(), s.hook.isRunning(), engine
		if options.after then options.after(s, seen) end
	end)
	return seen
end

helpers.describe("engine rows: written in order", function()
	helpers.it("writes each key, runs the action between them and the last one at the end", function()
		local order = {}
		local engine = giving({ { code = CTRL, value = 1 }, { tap = "first", binding = "dance" }, { code = CTRL, value = 0 } }, "last")
		local seen = press_a(engine, { on_tap = function(s) order[#order + 1] = #s.wire end })
		assert_eq(seen.wire, { "29:1", "29:0" })
		assert_eq({ seen.taps, order }, { { "first/dance", "last/source key" }, { 1, 2 } })
		assert_eq({ Engines.count(engine, "begin_delivery"), Engines.count(engine, "end_delivery") }, { 1, 1 })
	end)

	helpers.it("works with an engine that has no delivery and with nobody to run an action", function()
		local fields = { has_combinations = false, begin_delivery = false, end_delivery = false, output_holder = false }
		local rows = { { tap = "first" }, { code = CTRL, value = 1 } }
		assert_eq(press_a(giving(rows, "last", nil, fields)).taps, { "first/nil", "last/source key" })
		assert_eq(press_a(giving(rows, "last"), { no_tap = true }).wire, { "29:1" })
	end)

	helpers.it("writes nothing when the engine opens no delivery, and runs no action when it closes none", function()
		local closed = press_a(giving({ { code = CTRL, value = 1 } }, "last", { begin_delivery = function() return nil end }))
		assert_eq({ closed.wire, closed.taps }, { {}, {} })
		local unsettled = press_a(giving({ { code = CTRL, value = 1 } }, "last", { end_delivery = function() return false end }))
		assert_eq({ unsettled.wire, unsettled.taps }, { { "29:1" }, {} })
	end)

	helpers.it("lets a key the engine gives back whole reach the callbacks as the hand's", function()
		local engine = Engines.new({ process = function(_, code, value) return { { code = code, value = value, physical = true } } end }, PLAIN)
		press_a(engine, { after = function(s)
			assert_eq({ s.physical[1][5], s.first(s.chars) }, { Dispatch.KEYBOARD, { "a" } })
		end })
	end)

	helpers.it("lifts a key given back whole on the keyboard it went down on", function()
		local engine = Engines.new({ process = function(_, code, value)
			if code == KEY_S and value == 1 then return { { code = KEY_A, value = 0, physical = true } } end
			return { { code = code, value = value, physical = true } }
		end }, PLAIN)
		Dispatch.session({ engine = engine, keyboards = BOTH }, function(s)
			s.type({ KEY_A, 1 })
			s.queue(Dispatch.SECOND_SLOT, { Dispatch.EV_KEY, KEY_S, 1 })
			s.hook.pump()
			assert_eq(s.wire, { "30:1", "30:0" })
		end)
	end)

	helpers.it("raises the engine's own fault to the pump's caller, then goes on", function()
		local broken = true
		local engine = Engines.new({ process = function() if broken then error("engine fault", 0) end end }, PLAIN)
		Dispatch.session({ engine = engine }, function(s)
			s.queue(Dispatch.KEYBOARD_SLOT, { Dispatch.EV_KEY, KEY_A, 1 })
			local ok, err = pcall(s.hook.pump)
			assert_eq({ ok, err }, { false, "engine fault" })
			broken = false
			s.type({ KEY_S, 1 })
			assert_eq(s.wire, { "31:1" }, "the next pump works")
		end)
	end)
end)

helpers.describe("engine rows: what the engine is told", function()
	helpers.it("hears each key with its kernel time and keyboard, after the time that passed", function()
		for _, combinations in ipairs({ true, false }) do
			local heard, times = {}, {}
			local engine = Engines.new({
				process = function(_, code, value, at_ms, receipt)
					heard[#heard + 1] = { code, value, at_ms, receipt.source, receipt.physical_down }
				end,
				tick = function(_, now) times[#times + 1] = now; return {} end,
			}, { has_combinations = combinations })
			Dispatch.session({ engine = engine }, function(s)
				s.type({ KEY_A, 1, 5000 }, { KEY_A, 2, 7000 })
				assert_eq(heard, { { KEY_A, 1, 5, Dispatch.KEYBOARD, { [KEY_A] = true } }, { KEY_A, 2, 7, Dispatch.KEYBOARD, { [KEY_A] = true } } })
				assert_eq(times, { 5, 7, 7 }, "before each key, then once the queues are empty")
			end)
		end
	end)

	helpers.it("is not asked while the hook only observes", function()
		local engine = Engines.new({}, PLAIN)
		Dispatch.session({ engine = engine, observe = true }, function(s)
			s.type({ KEY_A, 1 })
			assert_eq(Engines.count(engine, "process"), 0)
			assert_eq(s.first(s.chars), { "a" })
		end)
	end)

	helpers.it("does not hear of the key when the time that passed ended the capture or the engine", function()
		for _, stop in ipairs({ true, false }) do
			local swap
			local engine = Engines.new({ tick = function() return { { tap = "swap" } } end }, PLAIN)
			Dispatch.session({ engine = engine, on_tap = function() swap() end }, function(s)
				swap = function() if stop then s.hook.stop() else s.hook.set_remapper(nil) end end
				s.type({ KEY_A, 1 })
				assert_eq(Engines.count(engine, "process"), 0)
				assert_eq(s.wire, {}, "nothing is written after the capture ended")
			end)
		end
	end)
end)

helpers.describe("engine rows: an engine or a capture that changed meanwhile", function()
	local rows = { { tap = "swap" }, { code = CTRL, value = 1 } }

	helpers.it("writes nothing more and still closes the delivery", function()
		for name, change in pairs({
			replaced = function(s) s.hook.set_remapper(Engines.new({}, PLAIN)) end,
			reinstalled = function(s) s.hook.set_remapper(s.engine) end,
			stopped = function(s) s.hook.stop() end,
		}) do
			local engine = giving(rows, "last")
			local seen = press_a(engine, { on_tap = change, before = function(s) s.engine = engine end })
			assert_eq({ seen.wire, seen.taps }, { {}, { "swap/nil" } }, name)
			assert_eq(Engines.count(engine, "end_delivery"), 1, name)
		end
	end)

	helpers.it("needs no delivery to stop there", function()
		local fields = { has_combinations = false, begin_delivery = false, end_delivery = false }
		local seen = press_a(giving(rows, "last", nil, fields), { on_tap = function(s) s.hook.stop() end })
		assert_eq(seen.wire, {})
	end)

	helpers.it("stops after a key whose own callback ended the capture", function()
		for _, delivery in ipairs({ true, false }) do
			local fields = { has_combinations = false }
			if not delivery then fields.begin_delivery, fields.end_delivery = false, false end
			local engine = giving({ { code = KEY_S, value = 1 }, { code = KEY_B, value = 1 } }, "last", nil, fields)
			local seen = press_a(engine, { start = { onChar = function() package.loaded["platform.input.keyboard_hook"].stop() end } })
			assert_eq({ seen.wire[1], seen.wire[2], seen.taps }, { "31:1", "31:0", {} }, "the key that was down is lifted")
			if delivery then assert_eq(Engines.count(engine, "end_delivery"), 1) end
		end
	end)
end)

helpers.describe("engine rows: keys pressed around the engine's life", function()
	helpers.it("lifts natively a key pressed before the engine came", function()
		local engine = Engines.new({ process = function() return {} end }, PLAIN)
		Dispatch.session(nil, function(s)
			s.type({ KEY_A, 1 })
			s.hook.set_remapper(engine)
			s.type({ KEY_A, 2 }, { KEY_A, 0 })
			assert_eq(s.wire, { "30:1", "30:2", "30:0" })
			assert_eq({ Engines.count(engine, "process"), Engines.count(engine, "activity") }, { 0, 2 }, "the engine only hears a key moved")
			s.type({ KEY_A, 1 })
			assert_eq(Engines.count(engine, "process"), 1, "the next press is the engine's")
		end)
	end)

	helpers.it("lifts natively with an engine that listens to no activity", function()
		Dispatch.session(nil, function(s)
			s.type({ KEY_A, 1 })
			s.hook.set_remapper(Engines.new({ process = function() return {} end }, { has_combinations = false, activity = false }))
			s.type({ KEY_A, 0 })
			assert_eq({ s.wire, s.hook.isRunning() }, { { "30:1", "30:0" }, true })
		end)
	end)

	helpers.it("swallows the rest of a press whose engine left", function()
		Dispatch.session({ engine = giving({}) }, function(s)
			s.type({ KEY_A, 1 })
			s.hook.set_remapper(nil)
			s.type({ KEY_A, 2 }, { KEY_A, 0 })
			assert_eq(s.wire, {}, "no key-up for a key that never went down")
			s.type({ KEY_A, 1 }, { KEY_A, 0 })
			assert_eq(s.wire, { "30:1", "30:0" })
		end)
	end)

	helpers.it("owes nothing for a press the engine already ended", function()
		Dispatch.session({ engine = giving({}) }, function(s)
			s.type({ KEY_A, 1 }, { KEY_A, 0 })
			s.hook.set_remapper(nil)
			s.type({ KEY_A, 1 }, { KEY_A, 0 })
			assert_eq(s.wire, { "30:1", "30:0" })
		end)
	end)

	helpers.it("writes the custody first, and leaves the hand a press handed back whole", function()
		for _, whole in ipairs({ true, false }) do
			local custody = {}
			local engine = Engines.new({ process = function(_, code, value)
				if code == KEY_A and value == 1 then custody = { { code = KEY_A, value = 1, physical = whole, holder = "held" } } end
				return {}
			end }, { has_combinations = false, take_custody = function() local held = custody; custody = {}; return held end })
			Dispatch.session({ engine = engine }, function(s)
				s.type({ KEY_A, 1 })
				assert_eq(s.wire, { "30:1" })
				s.hook.set_remapper(nil)
				s.type({ KEY_A, 0 })
				assert_eq(s.wire[2], whole and "30:0" or nil, "whole " .. tostring(whole))
			end)
		end
	end)

	helpers.it("ignores a repeat of a key this keyboard never pressed", function()
		Dispatch.session({ keyboards = BOTH }, function(s)
			s.type({ KEY_A, 1 })
			s.queue(Dispatch.SECOND_SLOT, { Dispatch.EV_KEY, KEY_A, 2 })
			s.hook.pump()
			assert_eq({ s.wire, s.first(s.chars), s.hook.isRunning() }, { { "30:1" }, { "a" }, true })
		end)
		Dispatch.session({ observe = true }, function(s)
			s.type({ KEY_A, 2 })
			assert_eq(s.first(s.chars), { "a" }, "an observed repeat is text the application already shows")
		end)
	end)
end)
