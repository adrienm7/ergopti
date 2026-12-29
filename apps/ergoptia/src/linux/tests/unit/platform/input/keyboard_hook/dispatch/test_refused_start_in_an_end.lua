--- tests/unit/platform/input/keyboard_hook/dispatch/test_refused_start_in_an_end.lua

--- ==============================================================================
--- MODULE: A Refused Start Inside An End
--- DESCRIPTION:
--- A callback of the end may stop the capture itself and ask for another one that
--- is refused. The outer end then says that it ended nothing more, and a capture
--- started as an emergency is logged keeps the lock it finds.
--- ==============================================================================

local helpers = require("tests.helpers")
local Custody = require("platform.input.modifier_custody")
local Dispatch = require("tests.support.platform.input.keyboard_hook.keyboard_hook_dispatch_fixture")

local assert_eq = helpers.assert_eq
local A, CAPS_LOCK = 30, 58

--- Stops the capture, then asks for one that nothing could type with.
local function refused_start(s)
	s.hook.stop()
	s.hook.start({ intercept = true })
end

--- An action that runs once.
local function once(action)
	return function(...)
		local run = action
		action = nil
		if run then return run(...) end
	end
end

helpers.describe("keyboard hook: an end overtaken by a refused start", function()
	helpers.it("answers no after its last mouse was told", function()
		local session
		Dispatch.session({ pointers = { Dispatch.MOUSE }, start = { onPointerEvent = once(function() refused_start(session) end) } }, function(s)
			session = s
			assert_eq({ s.hook.stop(), s.hook.isRunning() }, { false, false })
		end)
	end)

	helpers.it("answers no after it lifted a key", function()
		Dispatch.session(nil, function(s)
			s.type({ A, 1 })
			local after = once(function() refused_start(s) end)
			s.on.emit = function(emit, code, value)
				local written = emit(code, value)
				if value == 0 then after() end
				return written
			end
			assert_eq({ s.hook.stop(), s.wire }, { false, { "30:1", "30:0" } })
		end)
	end)

	helpers.it("answers no after an emergency retired the output", function()
		local broker, session = Custody.new(nil, nil), nil
		local after = once(function() refused_start(session) end)
		broker.retire = function() after(); return false end
		Dispatch.session({ start = { outputBroker = broker } }, function(s)
			session = s
			s.type({ A, 1 })
			s.on.emit = function() return false end
			assert_eq(s.hook.emergency_stop("the output failed"), false)
		end)
	end)
end)

helpers.describe("keyboard hook: a capture started as an emergency is logged", function()
	helpers.it("keeps the capital lock of the word being typed", function()
		local session, locked, arm, lost = nil, false, false, {}
		Dispatch.session({ before = function(s)
			s.layout.caps_locked = function() return locked end
			local logger = package.loaded["core.logger.engine.shim"]
			local write = logger.error
			logger.error = function(...)
				write(...)
				if arm then arm = false; session.hook.start(session.start) end
			end
		end }, function(s)
			session = s
			s.on.layout.process = function(process, code, value)
				if code == CAPS_LOCK and value == 1 then locked = not locked end
				return process(code, value)
			end
			s.hook.lock_caps_for_word(function() return true end, function(why) lost[#lost + 1] = why end)
			s.queue(Dispatch.KEYBOARD_SLOT, { fatal = "gone" })
			s.hook.pump()
			assert_eq(s.hook.isRecovering(), true)
			arm = true
			assert_eq({ s.hook.emergency_stop("the output failed"), s.hook.isRunning() }, { false, true })
			assert_eq({ s.hook.caps_word_lock_held(), lost }, { true, {} })
		end)
	end)
end)
