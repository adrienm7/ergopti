--- tests/unit/platform/input/keyboard_hook/dispatch/test_lost_with_its_mouse.lua

--- ==============================================================================
--- MODULE: A Keyboard Lost Together With The Mouse
--- DESCRIPTION:
--- A managed capture whose keyboard is gone, or lost its events, does not go on
--- without it: it ends, and the mouse that left at the same time is told of
--- nothing by it.
--- ==============================================================================

local helpers = require("tests.helpers")
local Dispatch = require("tests.support.platform.input.keyboard_hook.keyboard_hook_dispatch_fixture")

local function yes() return true end

--- Loses the keyboard by `losing(s)`, then finds no device at the next check.
local function lost(losing)
	local result
	Dispatch.session({ pointers = { Dispatch.MOUSE }, start = { onPointerEvent = true, onCaptureReacquired = yes } }, function(s)
		losing(s)
		s.hook.pump()
		s.keyboards, s.pointers = {}, {}
		local answer
		for _ = 1, s.hook.DEVICE_CHECK_TICKS do answer = s.hook.check_device() end
		result = { answer, s.hook.isRunning(), s.hook.isRecovering(), s.hook.last_stop().reason, s.first(s.reports) }
	end)
	return result
end

helpers.describe("keyboard hook: a managed keyboard that leaves with the mouse", function()
	helpers.it("ends the capture", function()
		helpers.assert_eq(lost(function(s) s.queue(Dispatch.KEYBOARD_SLOT, { fatal = "gone" }) end),
			{ false, false, false, "capture_retired", {} }, "unplugged")
		helpers.assert_eq(lost(function(s)
			s.queue(Dispatch.KEYBOARD_SLOT, { Dispatch.EV_SYN, 3, 0 })
			-- Its lease still closes it, but no longer types.
			s.on.reader.source_owner_current = function(current, ...)
				local _, cleanup, open = current(...)
				return false, cleanup, open
			end
		end), { false, false, false, "capture_retired", {} }, "its events lost")
	end)
end)
