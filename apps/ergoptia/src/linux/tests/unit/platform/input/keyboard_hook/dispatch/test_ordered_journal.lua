--- tests/unit/platform/input/keyboard_hook/dispatch/test_ordered_journal.lua

--- ==============================================================================
--- MODULE: A Key Combination's Ordered Journal
--- DESCRIPTION:
--- A combination hands the hook its outcome as ordered steps. Each step's keys
--- are written on the keyboard of the press that caused them, acknowledged, and
--- its action runs before the next step starts. Any refusal ends the journal:
--- the engine's own undo is written when it can be, and the capture stops when
--- it cannot, so no key is left down.
--- ==============================================================================

local helpers = require("tests.helpers")
local Dispatch = require("tests.support.platform.input.keyboard_hook.keyboard_hook_dispatch_fixture")
local Engines = require("tests.support.platform.input.keyboard_hook.keyboard_hook_dispatch_engine")

local assert_eq = helpers.assert_eq
local KEY_A, CTRL = 30, 29
local KB = Dispatch.KEYBOARD
local CTRL_DOWN, CTRL_UP = { code = CTRL, value = 1, holder = "pair" }, { code = CTRL, value = 0, holder = "pair" }

--- Runs one journal for a press of A.
--- @param build function (token, log) -> steps, frame fields
--- @param options table|nil { on_tap?, no_tap?, answers?, after?(s, seen) }
--- @return table seen { wire, log, taps, running, stop, frame, engine }
local function journal(build, options)
	options = options or {}
	local seen = { log = {}, taps = {} }
	local engine = Engines.buffering(KEY_A, function(token)
		local steps, fields = build(token, seen.log)
		seen.frame = Engines.journal(steps, fields)
		return {}, nil, nil, seen.frame
	end, options.answers)
	local function on_tap(action, binding)
		seen.taps[#seen.taps + 1] = action .. "/" .. tostring(binding)
		if options.on_tap then return options.on_tap(action, binding) end
	end
	Dispatch.session({ engine = engine, on_tap = not options.no_tap and on_tap or nil }, function(s)
		s.type({ KEY_A, 1 })
		seen.wire, seen.running, seen.engine = s.written(), s.hook.isRunning(), engine
		seen.stop = not seen.running and s.hook.last_stop().reason or nil
		if options.after then options.after(s, seen) end
	end)
	return seen
end

helpers.describe("ordered journal: what a step does, in order", function()
	helpers.it("writes the rows, runs the action between two fresh checks, then finishes", function()
		local seen = journal(function(token, log)
			return { Engines.step(token, log, { rows = { CTRL_DOWN }, tap = "copy", binding = "caps_lock" }) }
		end)
		assert_eq(seen.wire, { "29:1" })
		assert_eq(seen.taps, { "copy/caps_lock" })
		assert_eq(seen.log, { "fresh", "fresh", "ack true", "admit " .. KB, "fresh", "run " .. KB, "fresh",
			"restore " .. KB, "finish " .. KB })
		assert_eq({ seen.running, seen.frame.handed }, { true, 2 }, "the journal is asked until it is done")
	end)

	helpers.it("checks an empty step is still fresh before its state survives", function()
		local seen = journal(function(token, log) return { Engines.step(token, log) } end)
		assert_eq(seen.log, { "ack true", "admit " .. KB, "restore " .. KB, "fresh", "finish " .. KB })
		assert_eq({ seen.running, seen.wire }, { true, {} })
	end)

	helpers.it("writes the restoration on the same keyboard and acknowledges it", function()
		local seen = journal(function(token, log)
			return { Engines.step(token, log, { rows = { CTRL_DOWN }, restore = Engines.restoring({ CTRL_UP }, log) }) }
		end)
		assert_eq(seen.wire, { "29:1", "29:0" })
		assert_eq(seen.log[#seen.log - 1], "restored true")
		assert_eq(seen.log[#seen.log], "finish " .. KB)
		assert_eq(seen.running, true)
	end)

	helpers.it("runs several steps in the order they were handed", function()
		local seen = journal(function(token, log)
			return { Engines.step(token, log, { rows = { CTRL_DOWN } }), Engines.step(token, log, { tap = "copy" }),
				Engines.step(token, log, { rows = { CTRL_UP } }) }
		end)
		assert_eq(seen.wire, { "29:1", "29:0" })
		assert_eq(seen.taps, { "copy/nil" })
		assert_eq({ seen.running, seen.frame.handed }, { true, 4 })
	end)

	helpers.it("types the key itself afterwards when the journal asks for its replay", function()
		for _, replay in ipairs({ true, false }) do
			local seen = journal(function(token, log) return { Engines.step(token, log) }, { replay = replay } end)
			assert_eq(seen.wire, replay and { "30:1" } or {}, "replay " .. tostring(replay))
		end
	end)
end)

--- Every way one step can refuse, as the fields that replace a healthy step's.
local function refusals(log)
	local function raise() error("engine fault") end
	local function refuse() return false end
	local tap = { tap = "copy" }
	local function with(fields) for name, value in pairs(tap) do fields[name] = value end; return fields end
	return {
		["rows missing"] = { rows = false }, ["ack missing"] = { ack = false }, ["admit missing"] = { admit = false },
		["finish missing"] = { finish = false }, ["restore missing"] = { restore = false }, ["press missing"] = { buffered = false },
		["foreign press"] = { buffered = {} }, ["ack refused"] = { ack = refuse }, ["ack raised"] = { ack = raise },
		["admit refused"] = { admit = refuse }, ["admit raised"] = { admit = raise },
		["run missing"] = with({ run = false }), ["tap without fresh"] = with({ fresh = false }),
		["stale before the action"] = with({ fresh = refuse }), ["fresh raised"] = with({ fresh = raise }),
		["run refused"] = with({ run = refuse }), ["run raised"] = with({ run = raise }),
		["restore raised"] = { restore = raise }, ["restore of nothing"] = { restore = function() return nil end },
		["rows restored without a frame"] = { restore = function() return { CTRL_UP } end },
		["restoration without currency"] = { restore = Engines.restoring({}, log, { delivery_current = false }) },
		["restoration refused"] = { restore = Engines.restoring({}, log, { ack = refuse }) },
		["restoration raised"] = { restore = Engines.restoring({}, log, { ack = raise }) },
		["restoration without fresh"] = { rows = { CTRL_DOWN }, fresh = false, restore = Engines.restoring({}, log) },
		["empty step without fresh"] = { fresh = false }, ["empty step stale"] = { fresh = refuse },
		["empty step raised"] = { fresh = raise }, ["finish refused"] = { finish = refuse }, ["finish raised"] = { finish = raise },
	}
end

helpers.describe("ordered journal: a refusal", function()
	helpers.it("ends the journal there and stops a capture it cannot undo", function()
		for name in pairs(refusals({})) do
			local seen = journal(function(token, log)
				return { Engines.step(token, log, refusals(log)[name]), Engines.step(token, log, { tap = "later" }) }
			end)
			assert_eq({ seen.running, seen.stop }, { false, "emergency_stop" }, name)
			assert_eq(seen.frame.handed, 1, name .. ": no later step starts")
		end
	end)

	helpers.it("stops when a step goes stale while its action runs", function()
		local ran = false
		local seen = journal(function(token, log)
			return { Engines.step(token, log, { tap = "copy", fresh = function() return not ran end }) }
		end, { on_tap = function() ran = true end })
		assert_eq({ seen.running, seen.taps }, { false, { "copy/nil" } })
	end)

	helpers.it("stops when the journal itself fails or ends for another reason", function()
		local raised = journal(function() return {}, { next = function() error("engine fault") end } end)
		assert_eq(raised.running, false, "a journal that raises")
		local ended = journal(function() return {}, { last = "blocked" } end)
		assert_eq(ended.running, false, "an end that is not done")
		local odd = journal(function() return {}, { next = function() return "step" end } end)
		assert_eq(odd.running, false, "a step that is no table")
	end)

	helpers.it("stops when nobody runs the step's action", function()
		local seen = journal(function(token, log) return { Engines.step(token, log, { tap = "copy" }) } end, { no_tap = true })
		assert_eq(seen.running, false)
	end)

	helpers.it("tells the engine its rows were refused", function()
		local seen = journal(function(token, log)
			return { Engines.step(token, log, { rows = { CTRL_DOWN }, delivery_current = function() return false end }) }
		end)
		assert_eq(seen.log[#seen.log], "ack false")
		assert_eq({ seen.wire, seen.running }, { {}, false })
	end)

	helpers.it("asks an endless journal for sixty-four steps and no more", function()
		local asked = 0
		local seen = journal(function(token, log)
			return {}, { next = function() asked = asked + 1; return Engines.step(token, log) end }
		end)
		assert_eq({ asked, seen.running }, { 64, false })
	end)
end)

helpers.describe("ordered journal: the engine's own undo", function()
	--- A journal whose first step is refused after Ctrl went down.
	local function undone(abort, after)
		return journal(function(token, log)
			local step = Engines.step(token, log, { rows = { CTRL_DOWN }, finish = function() return false end })
			return { step }, { abort = abort(token, log) }
		end, { after = after })
	end
	local function retirement(log, fields)
		return function()
			local frame = { ack = function(accepted) log[#log + 1] = "undone " .. tostring(accepted); return true end }
			for name, value in pairs(fields or {}) do frame[name] = value end
			return { rows = { CTRL_UP }, frame = frame }
		end
	end

	helpers.it("writes the undo and keeps the capture", function()
		local seen = undone(function(_, log) return retirement(log) end)
		assert_eq(seen.wire, { "29:1", "29:0" })
		assert_eq(seen.log[#seen.log], "undone true")
		assert_eq(seen.running, true, "an undone combination costs nothing else")
	end)

	helpers.it("swallows the rest of a press the undo retired", function()
		local seen = undone(function(token, log) return retirement(log, { orphans = { token } }) end, function(s, seen)
			s.type({ KEY_A, 2 }, { KEY_A, 0 })
			s.type({ KEY_A, 1 }, { KEY_A, 0 })
			seen.wire = s.written()
		end)
		assert_eq(seen.wire, { "29:1", "29:0", "30:1", "30:0" }, "only the next press reaches the application")
	end)

	helpers.it("stops the capture when the undo is not one", function()
		local function raise() error("engine fault") end
		local cases = {
			["raises"] = function() return raise end,
			["answers nothing"] = function() return function() return nil end end,
			["has no rows"] = function() return function() return { frame = { ack = function() return true end } } end end,
			["has no frame"] = function() return function() return { rows = {} } end end,
			["cannot be acknowledged"] = function(_, log) return retirement(log, { ack = false }) end,
			["is refused"] = function(_, log) return retirement(log, { ack = function() return false end }) end,
			["fails its acknowledgement"] = function(_, log) return retirement(log, { ack = raise }) end,
			["names a foreign press"] = function(_, log) return retirement(log, { orphans = { {} } }) end,
		}
		for name, abort in pairs(cases) do
			assert_eq(undone(abort).stop, "emergency_stop", "an undo that " .. name)
		end
	end)
end)

helpers.describe("ordered journal: an engine replaced meanwhile", function()
	--- Swaps the engine from one callback of the step, then reads the journal.
	local function swapped(place, fields)
		local swap = function(value)
			return function()
				assert(package.loaded["platform.input.keyboard_hook"].set_remapper(Engines.new()))
				return value
			end
		end
		local broker
		local seen = journal(function(token, log)
			broker = require("platform.input.modifier_broker").for_channel(package.loaded["platform.input.uinput_writer"])
			local step = Engines.step(token, log, fields)
			local original = step[place]
			step[place] = function(...)
				local value = original(...)
				return swap(value)()
			end
			return { step, Engines.step(token, log, { tap = "later" }) }
		end)
		return seen, broker
	end

	helpers.it("runs nothing more and retires the output it no longer owns", function()
		for _, case in ipairs({ { "ack" }, { "admit" }, { "fresh" }, { "finish" }, { "run", { tap = "copy" } }, { "restore" } }) do
			local seen, broker = swapped(case[1], case[2])
			assert_eq(seen.log[#seen.log]:match("^%a+"), case[1], "nothing follows " .. case[1])
			assert_eq(seen.frame.handed, 1, case[1])
			assert_eq(broker.output_retired(), true, case[1] .. ": the old output is closed")
		end
	end)

	helpers.it("does not call a stale engine's undo", function()
		local aborted = false
		journal(function(token, log)
			return { Engines.step(token, log, { finish = function()
				assert(package.loaded["platform.input.keyboard_hook"].set_remapper(Engines.new()))
				return true
			end }) }, { abort = function() aborted = true end }
		end)
		assert_eq(aborted, false)
	end)
end)
