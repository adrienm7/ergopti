--- tests/unit/platform/input/keyboard_hook/dispatch/test_due_holds.lua

--- ==============================================================================
--- MODULE: What The Engine Owes As Time Passes
--- DESCRIPTION:
--- Before each key and whenever the queues are empty, the hook tells the engine
--- the time on the events' clock and writes what came due: a hold on the
--- keyboard its key went down on, an action, an owned frame or an ordered
--- journal. A due batch the hook cannot settle never repeats for ever.
--- ==============================================================================

local helpers = require("tests.helpers")
local Dispatch = require("tests.support.platform.input.keyboard_hook.keyboard_hook_dispatch_fixture")
local Engines = require("tests.support.platform.input.keyboard_hook.keyboard_hook_dispatch_engine")

local assert_eq = helpers.assert_eq
local KEY_A, KEY_S, CTRL = 30, 31, 29
local CTRL_DOWN, CTRL_UP = { code = CTRL, value = 1, holder = "due" }, { code = CTRL, value = 0, holder = "due" }

--- An engine that owes each batch of `batches` once, from its second tick on.
local function owing(batches, answers)
	answers = answers or {}
	local token
	answers.process = answers.process or function(engine, code, value, at_ms)
		if value == 1 and not token then
			token = package.loaded["platform.input.keyboard_hook"].capture_buffered_input(engine, code, at_ms)
		end
		return {}
	end
	answers.tick = function()
		if not token then return {} end
		local batch = table.remove(batches, 1)
		return batch and batch(token) or {}
	end
	return Engines.new(answers)
end

--- Presses A, lets the queues empty, and reads what was written and run.
local function due(batches, options)
	options = options or {}
	local seen = { taps = {} }
	local engine = owing(batches, options.answers)
	Dispatch.session({ engine = engine, start = options.start, before = options.before,
		on_tap = not options.no_tap and function(action, binding)
			seen.taps[#seen.taps + 1] = action .. "/" .. tostring(binding)
		end or nil }, function(s)
		s.type({ KEY_A, 1 })
		seen.wire, seen.running, seen.engine, seen.physical = s.written(), s.hook.isRunning(), engine, s.physical
		seen.ticks = s.perf.snapshot().counts["taphold.ticks"]
		if options.after then options.after(s, seen) end
	end)
	return seen
end

local function rows(...)
	local batch = { ... }
	return function() return batch end
end

helpers.describe("due holds: plain rows", function()
	helpers.it("writes a due hold and runs a due action, in their order", function()
		local seen = due({ rows(CTRL_DOWN, { tap = "copy", binding = "caps_lock" }, CTRL_UP) })
		assert_eq(seen.wire, { "29:1", "29:0" })
		assert_eq(seen.taps, { "copy/caps_lock" })
		assert_eq(seen.ticks, 2, "once before the key and once when the queues were empty")
	end)

	helpers.it("runs no action when nobody listens", function()
		assert_eq(due({ rows({ tap = "copy" }, CTRL_DOWN) }, { no_tap = true }).wire, { "29:1" })
	end)

	helpers.it("writes the keys in the engine's custody after the due ones", function()
		local due_rows, custody = { CTRL_DOWN }, { { code = KEY_S, value = 1, holder = "custody" } }
		local pressed = false
		local engine = Engines.new({ process = function() pressed = true; return {} end,
			tick = function() if not pressed then return {} end; local rows_due = due_rows; due_rows = {}; return rows_due end },
			{ take_custody = function() if not pressed then return {} end; local held = custody; custody = {}; return held end })
		Dispatch.session({ engine = engine }, function(s)
			s.type({ KEY_A, 1 })
			assert_eq(s.wire, { "31:1", "29:1" }, "custody taken by the press goes out with it, the due hold after")
			custody, due_rows = { { code = KEY_S, value = 0, holder = "custody" } }, { CTRL_UP }
			s.hook.pump()
			assert_eq({ s.wire[3], s.wire[4] }, { "29:0", "31:0" }, "at a tick the custody follows the due rows")
		end)
	end)

	helpers.it("writes a due hold on the keyboard its key went down on", function()
		local engine = Engines.new({ process = function() return {} end })
		local owed
		engine.answers.tick = function() local batch = owed or {}; owed = nil; return batch end
		Dispatch.session({ engine = engine, keyboards = { Dispatch.KEYBOARD, Dispatch.SECOND } }, function(s)
			s.queue(Dispatch.SECOND_SLOT, { Dispatch.EV_KEY, KEY_S, 1 })
			s.hook.pump()
			for owner, path in pairs({ [KEY_S] = Dispatch.SECOND, [KEY_A] = Dispatch.KEYBOARD }) do
				owed = { { code = 100 + owner, value = 1, owner = owner, holder = "hold " .. owner } }
				s.hook.pump()
				assert_eq(s.physical[#s.physical][5]:sub(-#path), path, "the hold of key " .. owner)
			end
			assert_eq(#s.wire, 2)
		end)
	end)

	helpers.it("stops writing a batch whose engine an earlier row replaced", function()
		local hook
		Dispatch.session({ engine = owing({ rows({ tap = "swap" }, CTRL_DOWN) }),
			on_tap = function() assert_eq(hook.set_remapper(nil), true, "the action removes the engine") end }, function(s)
			hook = s.hook
			s.type({ KEY_A, 1 })
			assert_eq(s.written(), {}, "the due hold of a replaced engine is not written")
			assert_eq(hook.isRunning(), false, "an engine replaced inside its own batch stops the capture")
		end)
	end)
end)

helpers.describe("due holds: an owned frame", function()
	local function owned(log, fields, tap)
		return function(token)
			local frame = Engines.step(token, log, fields)
			frame.tap, frame.binding = tap, "pair"
			return { { owned_rows = { CTRL_DOWN }, frame = frame, tap = tap, binding = "pair" } }
		end
	end

	helpers.it("writes its rows, acknowledges them and runs its action on the press's keyboard", function()
		local log = {}
		local seen = due({ owned(log, { fresh = false }, "copy") })
		assert_eq(log, { "ack true", "admit " .. Dispatch.KEYBOARD, "run " .. Dispatch.KEYBOARD })
		assert_eq({ seen.wire, seen.running, seen.taps }, { { "29:1" }, true, { "copy/pair" } })
	end)

	helpers.it("only writes and acknowledges a frame that buffered no press", function()
		local log = {}
		local seen = due({ owned(log, { fresh = false, buffered = false }, "copy") })
		assert_eq(log, { "ack true" })
		assert_eq({ seen.wire, seen.running, seen.taps }, { { "29:1" }, true, {} })
	end)

	helpers.it("runs nothing more after a refused acknowledgement or retirement", function()
		for name, fields in pairs({ ack = { fresh = false, ack = function() return false end },
			orphan = { fresh = false, orphans = { {} } } }) do
			local seen = due({ owned({}, fields, "copy") })
			assert_eq({ seen.taps, seen.running }, { {}, true }, name)
		end
	end)

	helpers.it("swallows the rest of a press the frame retired", function()
		local seen = due({ function(token)
			return { { owned_rows = {}, frame = Engines.step(token, {}, { orphans = { token } }) } }
		end }, { after = function(s) s.type({ KEY_A, 0 }) end })
		assert_eq(Engines.count(seen.engine, "process"), 1, "the engine never hears of that release")
	end)

	helpers.it("stops on a foreign press or a press no longer admitted", function()
		for name, fields in pairs({ foreign = { buffered = {} }, admission = { fresh = false, admit = function() return false end } }) do
			local seen = due({ owned({}, fields, "copy") })
			assert_eq({ seen.running, seen.taps }, { false, {} }, name)
		end
	end)

	helpers.it("lets the engine go once a failed output is closed", function()
		local acknowledged = {}
		local seen = due({ owned({}, { ack = function() return false end }) }, {
			answers = Engines.holding({ CTRL_UP }, acknowledged),
			before = function(s) s.refuse = function(code) return code == CTRL end end,
			after = function(s, seen) seen.replaced = s.hook.set_remapper(nil) end })
		assert_eq({ seen.running, seen.replaced, acknowledged }, { false, true, { true } })
	end)

	helpers.it("lets the engine go on a live output after a plain refusal", function()
		local acknowledged = {}
		local seen = due({ owned({}, { ack = function() return false end }) }, {
			answers = Engines.holding({ CTRL_UP }, acknowledged),
			after = function(s, seen) seen.replaced = s.hook.set_remapper(nil) end })
		assert_eq({ seen.running, seen.replaced, acknowledged }, { true, true, { true } })
	end)
end)

helpers.describe("due holds: an ordered journal", function()
	local function journal(log, fields)
		return function(token)
			return { { owned_rows = {}, frame = Engines.journal({ Engines.step(token, log, fields) }) } }
		end
	end

	helpers.it("runs it, then asks at once whether another came due", function()
		local log = {}
		local seen = due({ journal(log, { rows = { CTRL_DOWN } }), journal(log, { rows = { CTRL_UP } }) })
		assert_eq(seen.wire, { "29:1", "29:0" })
		assert_eq(seen.ticks, 4, "one tick before the key, then one per journal and one that found nothing")
	end)

	helpers.it("stops there when the journal is refused", function()
		local seen = due({ journal({}, { finish = function() return false end }), rows(CTRL_DOWN) })
		assert_eq({ seen.running, seen.wire }, { false, {} })
	end)

	helpers.it("refuses a journal that shares its batch", function()
		local first = journal({})
		local seen = due({ function(token) local batch = first(token); batch[2] = CTRL_DOWN; return batch end })
		assert_eq({ seen.running, seen.wire }, { false, {} })
	end)

	helpers.it("stops the capture after sixty-four journals in a row", function()
		local ran, batches = 0, {}
		for index = 1, 80 do
			batches[index] = function(token)
				ran = ran + 1
				return journal({})(token)
			end
		end
		local seen = due(batches)
		assert_eq({ ran, seen.running }, { 64, false })
	end)
end)
