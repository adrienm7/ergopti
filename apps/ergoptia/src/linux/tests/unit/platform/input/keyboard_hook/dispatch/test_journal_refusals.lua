--- tests/unit/platform/input/keyboard_hook/dispatch/test_journal_refusals.lua

--- ==============================================================================
--- MODULE: What A Refused Journal Step Leaves Undone
--- DESCRIPTION:
--- A step of an ordered journal is refused before its first effect when it is
--- incomplete, runs no action once stale, tells its engine the truth about each
--- refused row, and arms no one-shot Shift its action did not ask for.
--- ==============================================================================

local helpers = require("tests.helpers")
local Dispatch = require("tests.support.platform.input.keyboard_hook.keyboard_hook_dispatch_fixture")
local Engines = require("tests.support.platform.input.keyboard_hook.keyboard_hook_dispatch_engine")

local assert_eq = helpers.assert_eq
local A, CTRL, ARM = 30, 29, "one_shot_shift"
local CTRL_DOWN, CTRL_UP = { code = CTRL, value = 1, holder = "pair" }, { code = CTRL, value = 0, holder = "pair" }

local function refuse() return false end

--- Presses A, whose journal hands the one step `build(token, log)` returns.
--- @param options table|nil { on_tap?, before?(s), frame?(log) }
--- @return table seen { log, taps, wire, running, armed, retired }
local function press(build, options)
	options = options or {}
	local seen = { log = {}, taps = 0 }
	local engine = Engines.buffering(A, function(token)
		return {}, nil, nil, Engines.journal({ build(token, seen.log) }, options.frame and options.frame(seen.log))
	end)
	local session
	Dispatch.session({ engine = engine, before = options.before, on_tap = function(...)
		seen.taps = seen.taps + 1
		if options.on_tap then return options.on_tap(session, ...) end
	end }, function(s)
		session = s
		s.type({ A, 1 })
		seen.wire, seen.running, seen.armed = s.written(), s.hook.isRunning(), s.armed ~= nil
		seen.retired = require("platform.input.modifier_broker").for_channel(s.writer).output_retired()
	end)
	return seen
end

helpers.describe("ordered journal: an incomplete step", function()
	helpers.it("has no effect at all", function()
		for _, name in ipairs({ "rows", "ack", "admit", "finish", "restore", "buffered" }) do
			local seen = press(function(token, log)
				return Engines.step(token, log, name == "rows" and { rows = false } or { rows = { CTRL_DOWN }, [name] = false })
			end)
			assert_eq({ seen.log, seen.wire, seen.running }, { {}, {}, false }, name)
		end
	end)

	helpers.it("is not asked whether it is fresh when nothing can run its action", function()
		local seen = press(function(token, log) return Engines.step(token, log, { tap = "copy", run = false }) end)
		assert_eq(seen.log, { "ack true", "admit " .. Dispatch.KEYBOARD })
	end)
end)

helpers.describe("ordered journal: a refused step", function()
	helpers.it("runs no action once it is stale", function()
		local function raise() error("engine fault") end
		for name, fresh in pairs({ stale = refuse, raised = raise }) do
			local seen = press(function(token, log) return Engines.step(token, log, { tap = "copy", fresh = fresh }) end)
			assert_eq({ seen.taps, seen.running }, { 0, false }, name)
		end
	end)

	helpers.it("tells the engine that a restoration was refused, whatever it answers", function()
		local seen = press(function(token, log)
			return Engines.step(token, log, { restore = Engines.restoring({ CTRL_UP }, log, { delivery_current = refuse }) })
		end)
		assert_eq(seen.log[#seen.log], "restored false")
		assert_eq({ seen.wire, seen.running }, { {}, false })
	end)

	helpers.it("tells the engine that its undo was refused, and stops", function()
		local refusing = false
		local seen = press(function(token, log)
			return Engines.step(token, log, { rows = { CTRL_DOWN }, finish = function() refusing = true; return false end })
		end, { before = function(s) s.refuse = function(code, value) return refusing and code == CTRL and value == 0 end end,
			frame = function(log)
				return { abort = function()
					return { rows = { CTRL_UP }, frame = { ack = function(accepted) log[#log + 1] = "undone " .. tostring(accepted); return true end } }
				end }
			end })
		assert_eq(seen.log[#seen.log], "undone false")
		assert_eq(seen.running, false)
	end)

	helpers.it("does not type the key it was asked to replay", function()
		for _, undone in ipairs({ true, false }) do
			local seen = press(function(token, log) return Engines.step(token, log, { finish = refuse }) end, { frame = function()
				return { replay = true, abort = undone and function()
					return { rows = {}, frame = { ack = function() return true end } }
				end or nil }
			end })
			assert_eq({ seen.wire, seen.running }, { {}, undone }, "undone " .. tostring(undone))
		end
	end)
end)

helpers.describe("ordered journal: an engine replaced or stopped during a step", function()
	helpers.it("ends the journal and closes the output the step was writing to", function()
		for _, how in ipairs({ "replaced", "stopped" }) do
			for _, place in ipairs({ "ack", "admit", "finish" }) do
				local session
				local seen = press(function(token, log)
					local step = Engines.step(token, log)
					local original = step[place]
					step[place] = function(...)
						original(...)
						if how == "stopped" then session.hook.stop() else assert(session.hook.set_remapper(Engines.new())) end
						return true
					end
					return step
				end, { before = function(s) session = s end })
				assert_eq(seen.log[#seen.log]:match("^%a+"), place, how .. " in " .. place)
				assert_eq({ seen.running, seen.retired }, { how == "replaced", true }, how .. " in " .. place)
			end
		end
	end)
end)

helpers.describe("ordered journal: the action's own answer", function()
	--- Presses A with a step whose frame returns what the action answered.
	local function answered(tap, action, before)
		return press(function(token, log)
			return Engines.step(token, log, { tap = tap, run = function(callback) return callback(tap, "pair") end })
		end, { on_tap = action, before = before })
	end

	helpers.it("reaches the engine unchanged for an ordinary action", function()
		assert_eq(answered("copy", function() return true end).running, true)
		assert_eq(answered("copy", refuse).running, false)
	end)

	helpers.it("refuses the step when a one-shot Shift is not armed as asked", function()
		local function arm() return ARM end
		assert_eq({ answered(ARM, arm).running, answered(ARM, arm).armed }, { true, true })
		local cases = {
			["the action asks for another"] = { function() return "copy" end },
			["the lease is not granted"] = { arm, function(s) s.on.issuer.capture_input_guard = function() return nil end end },
			["the lease is stale"] = { arm, function(s) s.on.issuer.capture_input_guard = function() return refuse end end },
			["the issuer refuses"] = { arm, function(s) s.on.issuer.arm_one_shot = refuse end },
		}
		for name, case in pairs(cases) do
			assert_eq(answered(ARM, case[1], case[2]).running, false, name)
		end
	end)
end)
