--- tests/unit/platform/input/keyboard_hook/dispatch/test_first_failure_named.lua

--- ==============================================================================
--- MODULE: Which Failure An Emergency Names
--- DESCRIPTION:
--- A callback may fail while the output fails too, or after it stopped the capture
--- itself. The key is still settled, the last word is the output's, and a stop that
--- was wanted is never reported as a fault.
--- ==============================================================================

local helpers = require("tests.helpers")
local Dispatch = require("tests.support.platform.input.keyboard_hook.keyboard_hook_dispatch_fixture")
local Engines = require("tests.support.platform.input.keyboard_hook.keyboard_hook_dispatch_engine")
local Broker = require("platform.input.modifier_broker")

local assert_eq = helpers.assert_eq
local A, S, SHIFT, ARM = 30, 31, 42, "one_shot_shift"
local DROPPED, REPORT = { Dispatch.EV_SYN, 3, 0 }, { Dispatch.EV_SYN, 0, 0 }

local function refuses() return true end

helpers.describe("keyboard hook: a hold callback that fails", function()
	helpers.it("does not hide that the key could not be lifted", function()
		Dispatch.session({ start = { onHold = function() error("no metrics", 0) end } }, function(s)
			s.type({ A, 1 })
			s.refuse = refuses
			s.type({ A, 0 })
			assert_eq(s.hook.last_stop().detail, "raw ownership settlement failed (value=0): busy")
		end)
	end)

	helpers.it("leaves a stop that it had asked for a wanted one", function()
		local session
		Dispatch.session({ start = { onHold = function()
			session.hook.stop()
			session.writer.close_owned(session.output)
			error("no metrics", 0)
		end } }, function(s)
			session = s
			s.type({ A, 1 }, { A, 0 })
			assert_eq({ s.hook.last_stop().deliberate, s.hook.last_stop().reason }, { true, "owner_stop" })
		end)
	end)
end)

helpers.describe("keyboard hook: lost events on a reader that something else loaded", function()
	helpers.it("name the key that could not be settled, and leave none held", function()
		for detail, down in pairs({ ["could not release a key lost during queue overflow"] = {},
			["could not restore a key held during queue overflow"] = { [A] = true, [S] = true } }) do
			Dispatch.session({ warm_reader = true }, function(s)
				s.type({ A, 1 })
				s.keyboard(DROPPED)
				s.device.down[Dispatch.KEYBOARD_SLOT] = down
				s.refuse = refuses
				s.keyboard(REPORT)
				assert_eq({ s.hook.last_stop().detail, s.hook.held_forwarded_keys() }, { "evdev resynchronization failed: " .. detail, {} })
			end)
		end
	end)
end)

--- Runs a session whose A arms a one-shot Shift, and whose S spends it.
local function with_arm(options, body)
	local session
	local engine = Engines.new({ process = function(_, code, value)
		if code == S and value == 1 then
			session.owner_state = "consumed"
			return { { code = SHIFT, value = 1, holder = "shot" } }
		end
		if code ~= A or value ~= 1 then return {} end
		local frame = Engines.step(nil, {}, { fresh = false, run = function(callback) return callback(ARM, "pair") end })
		frame.owned = true
		return {}, ARM, "pair", frame
	end })
	Dispatch.session({ engine = engine, keyboards = options.keyboards, start = options.start,
		on_tap = function() if options.on_tap then options.on_tap(session) end return ARM end,
		before = function(s) session = s; if options.before then options.before(s) end end }, body)
end

helpers.describe("keyboard hook: a one-shot Shift asked for at a bad moment", function()
	helpers.it("is not armed while another keyboard is not genuine", function()
		with_arm({ keyboards = { Dispatch.KEYBOARD, Dispatch.SECOND }, before = function(s)
			s.on.finder.physical_sources = function(list, paths)
				local rows = list(paths)
				if rows[2] then rows[2].physical = false end
				return rows
			end
		end }, function(s)
			s.type({ A, 1, 5000 })
			assert_eq(s.hook.arm_action_one_shot(), true, "nothing holds one yet")
		end)
	end)

	helpers.it("is refused without failing when the output cannot say that it ended", function()
		local broker, answers = Broker.controlled(), nil
		broker.output_retired = nil
		with_arm({ start = { outputBroker = broker }, on_tap = function(s) answers = { pcall(s.hook.capture_input_owner) } end }, function(s)
			s.type({ A, 1, 5000 })
			assert_eq({ answers[1], answers[2] }, { true })
		end)
	end)

	helpers.it("keeps a capture on another output from changing its keyboards", function()
		with_arm({}, function(s)
			s.type({ A, 1, 5000 }, { S, 1 })
			s.queue(Dispatch.KEYBOARD_SLOT, { fatal = "gone" })
			s.hook.pump()
			s.start.outputBroker = Broker.controlled()
			s.hook.start(s.start)
			s.keyboards = { Dispatch.KEYBOARD, Dispatch.SECOND }
			for _ = 1, s.hook.DEVICE_CHECK_TICKS do s.hook.check_device() end
			assert_eq({ s.hook.isRunning(), s.hook.last_stop().reason }, { false, "capture_retired" })
		end)
	end)
end)

helpers.describe("keyboard hook: an engine taken out before the first capture", function()
	--- Takes out, before any start, an engine that owed `rows`.
	local function owing(rows, check)
		local owed = rows
		local engine = Engines.new({ release_all = function() local out = owed; owed = {}; return out end }, { has_combinations = false })
		Dispatch.session({ idle = true }, function(s)
			s.hook.set_remapper(engine)
			check(s, s.hook.set_remapper(nil))
		end)
	end

	helpers.it("leaves no modifier held, whatever it owed", function()
		owing({ { code = SHIFT, value = 1 }, { code = SHIFT, value = 0 } }, function(s) assert_eq(s.hook.held_modifiers(), {}) end)
		owing({ { code = 58, value = 0 } }, function(_, removed) assert_eq(removed, true, "Caps Lock") end)
	end)
end)
