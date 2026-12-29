--- tests/unit/platform/input/keyboard_hook/dispatch/test_lease_changes.lua

--- ==============================================================================
--- MODULE: One Change At A Time Under An Armed Shift Or A Kept Press
--- DESCRIPTION:
--- The right to arm Shift, the arm itself and a press an engine keeps waiting all
--- name one engine, one set of keyboards and one press. The checks behind them
--- overlap; each case below changes a single thing, so that the one check that
--- sees it is the one that answers.
--- ==============================================================================

local helpers = require("tests.helpers")
local Dispatch = require("tests.support.platform.input.keyboard_hook.keyboard_hook_dispatch_fixture")
local Engines = require("tests.support.platform.input.keyboard_hook.keyboard_hook_dispatch_engine")

local assert_eq = helpers.assert_eq
local A, ARM = 30, "one_shot_shift"

local function yes() return true end

--- Runs a combination on A whose action arms Shift, through one same callback.
--- @param options table { action?(session), start?, before?(session) }
--- @param body function (session, engine, callback)
local function armed_session(options, body)
	local session
	local engine = Engines.new({ process = function(_, code, value)
		if code ~= A or value ~= 1 then return {} end
		local frame = Engines.step(nil, {}, { fresh = false, run = function(callback) return callback(ARM, "pair") end })
		frame.owned = true
		return {}, ARM, "pair", frame
	end })
	local function on_tap()
		if options.action then options.action(session) end
		return ARM
	end
	Dispatch.session({ engine = engine, on_tap = on_tap, start = options.start, before = function(s)
		session = s
		if options.before then options.before(s) end
	end }, function(s)
		s.type({ A, 1, 5000 })
		body(s, engine, on_tap)
	end)
end

--- Gives the keyboard another name, which the kernel's next answer carries.
local function rename_keyboard(s)
	s.on.finder.physical_sources = function(base, paths)
		local rows = base(paths)
		for _, row in ipairs(rows) do row.name = "renamed keyboard" end
		return rows
	end
	s.hook.physical_source_receipt()
end

helpers.describe("armed Shift: one thing changed", function()
	helpers.it("is not current while the keyboards are being looked at again", function()
		armed_session({}, function(s)
			local during
			s.on.finder.find_devices = function(base) during = s.armed.current(); return base() end
			for _ = 1, s.hook.DEVICE_CHECK_TICKS do s.hook.check_device() end
			assert_eq({ during, s.armed.current() }, { false, true })
		end)
	end)

	helpers.it("ends when the same engine is installed again with the same callback", function()
		armed_session({}, function(s, engine, on_tap)
			assert_eq(s.armed.current(), true)
			assert_eq(s.hook.set_remapper(engine, on_tap), true)
			assert_eq(s.armed.current(), false, "the engine was let go of in between")
		end)
	end)

	helpers.it("ends when the keyboard turns out to be another one", function()
		armed_session({}, function(s)
			assert_eq(s.armed.current(), true)
			rename_keyboard(s)
			assert_eq(s.armed.current(), false)
		end)
	end)

	helpers.it("ends when the kernel lost events of its keyboard", function()
		armed_session({}, function(s)
			s.keyboard({ Dispatch.EV_SYN, 3, 0 })
			assert_eq(s.armed.current(), false)
		end)
	end)
end)

helpers.describe("right to arm: asked for inside the action", function()
	helpers.it("is not given a second time once the keyboard changed", function()
		local first, second
		armed_session({ action = function(s)
			first = s.hook.capture_input_owner()
			rename_keyboard(s)
			second = s.hook.capture_input_owner()
		end }, function() end)
		assert_eq({ first ~= nil, second }, { true })
	end)

	helpers.it("arms once, even when a refused change of keymap withdrew the arm", function()
		local answers
		armed_session({ action = function(s)
			local lease = s.hook.capture_input_owner()
			answers = { s.hook.arm_one_shot(lease), s.hook.refresh_capture("azerty", function() return false end, yes),
				s.hook.arm_one_shot(lease), s.hook.isRunning() }
		end }, function() end)
		assert_eq(answers, { true, false, false, true })
	end)
end)

helpers.describe("kept press: one thing changed", function()
	helpers.it("is refused to an engine that was installed while another one decides", function()
		local session, answer
		local other = Engines.new()
		local engine = Engines.new({ process = function(_, code, value, at_ms)
			if code == A and value == 1 then
				session.hook.set_remapper(other)
				answer = { session.hook.capture_buffered_input(other, A, at_ms) }
			end
			return {}
		end })
		Dispatch.session({ engine = engine, before = function(s) session = s end }, function(s) s.type({ A, 1, 5000 }) end)
		assert_eq(answer, {})
	end)

	helpers.it("is refused for a second down of a key whose first one still counts", function()
		local session
		local kept = {}
		local engine = Engines.new({ process = function(engine, code, value, at_ms)
			if code == A and value == 1 then
				kept[#kept + 1] = #kept == 1 and session.hook.capture_buffered_input(engine, A, at_ms) ~= nil
			end
			return {}
		end })
		Dispatch.session({ engine = engine, before = function(s) session = s end }, function(s)
			s.type({ A, 1, 5000 }, { A, 1, 6000 })
		end)
		assert_eq(kept, { false, false }, "the press that is held is the first one")
	end)
end)
