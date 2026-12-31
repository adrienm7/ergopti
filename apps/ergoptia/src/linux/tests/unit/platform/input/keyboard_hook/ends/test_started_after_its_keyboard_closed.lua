--- tests/unit/platform/input/keyboard_hook/ends/test_started_after_its_keyboard_closed.lua

--- ==============================================================================
--- MODULE: Started Again After Its Keyboard Was Closed
--- DESCRIPTION:
--- A keyboard closed behind the hook's back tells of no key-up. The start that
--- follows owes nothing to what was held, taken, lost or pinned before it.
--- ==============================================================================

local helpers = require("tests.helpers")
local Dispatch = require("tests.support.platform.input.keyboard_hook.keyboard_hook_dispatch_fixture")

local assert_eq = helpers.assert_eq
local SLOT = Dispatch.KEYBOARD_SLOT
local A, B = 30, 48
local REPEAT = 2

--- Closes the keyboard, waits for the hook to notice, and starts it again.
local function start_again(s)
	s.reader.close(SLOT)
	s.hook.pump()
	assert_eq({ s.hook.isRunning(), s.hook.isRecovering() }, { false, true })
	s.device.down = {}
	assert_eq(s.hook.start(s.start), true)
	s.wire = {}
end

helpers.describe("keyboard hook: started again after its keyboard was closed", function()
	helpers.it("holds no key of before", function()
		Dispatch.session({}, function(s)
			s.type({ A, 1 })
			start_again(s)
			assert_eq(s.hook.held_forwarded_keys(), {})
			s.type({ A, REPEAT })
			assert_eq(s.wire, {}, "a repeat has no press to repeat")
		end)
	end)

	helpers.it("reads the keyboard at once, though events had been lost", function()
		Dispatch.session({}, function(s)
			s.keyboard({ Dispatch.EV_SYN, 3, 0 })
			start_again(s)
			s.type({ B, 1 }, { B, 0 })
			assert_eq(s.wire, { "48:1", "48:0" })
		end)
	end)

	helpers.it("asks its consumer about a key that had been taken", function()
		local asked, ended = 0, 0
		Dispatch.session({ start = { onConsume = function(detail)
			if detail.code ~= A then return nil end
			asked = asked + 1
			return asked == 1 and { consume = true, repeat_callback = function() return true end,
				release_callback = function() ended = ended + 1 end } or nil
		end } }, function(s)
			s.type({ A, 1 })
			start_again(s)
			s.type({ A, 1 }, { A, 0 })
			assert_eq({ asked, s.wire }, { 2, { "30:1", "30:0" } })
			s.hook.while_released(function() s.device.down[SLOT] = { [A] = true } end)
			s.type({ A, 0 })
			assert_eq(ended, 0, "the key that closed a dialog is no end of the earlier press")
		end)
	end)

	helpers.it("keeps a pinned keyboard open that had been missing", function()
		Dispatch.session({ idle = true }, function(s)
			s.start.device, s.start.pinned = Dispatch.KEYBOARD, true
			s.hook.start(s.start)
			local function check() for _ = 1, s.hook.DEVICE_CHECK_TICKS do s.hook.check_device() end end
			local available = false
			s.on.reader.is_available = function() return available end
			s.reader.close(SLOT)
			s.hook.pump()
			check()
			available = true
			assert_eq(s.hook.start(s.start), true)
			local opened = 0
			s.on.reader.open = function(open, ...) opened = opened + 1; return open(...) end
			check()
			assert_eq({ opened, s.hook.isRunning() }, { 0, true }, "it is there already")
		end)
	end)
end)
