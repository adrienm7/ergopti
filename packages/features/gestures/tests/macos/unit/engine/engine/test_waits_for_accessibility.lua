--- tests/unit/gestures/engine/engine/test_waits_for_accessibility.lua

--- ==============================================================================
--- MODULE: Gestures Without the Accessibility Permission
--- DESCRIPTION:
--- A gesture ends in a posted key, click or window move that macOS refuses
--- without the permission, and a refused start used to turn the saved switch
--- off for the session. These check that Gestures keeps the user's choice, owns
--- no native runtime while it waits, starts with the grant and releases
--- everything when the permission is removed (boot-without-accessibility).
--- ==============================================================================

local helpers = require("tests.helpers")
local with_fixture = require("tests.support.gestures.runtime_fixture").with_fixture

helpers.describe("gestures follow the Accessibility permission (boot-without-accessibility)", function()
	local function gate() return require("keyboard.adapters.event_tap_gate") end

	helpers.it("keep the switch on, start nothing, then start with the grant", function()
		with_fixture({}, function(gestures, _, watcher)
			gate().close("test")
			helpers.assert_eq(gestures.enable_all(), true, "the saved switch must not be demoted")
			helpers.assert_eq(gestures.is_enabled(), true)
			helpers.assert_eq(watcher.start_calls, 0)
			helpers.assert_nil(_G.ERGOPTI_GESTURE_PRIMER)
			gate().open("test")
			helpers.assert_eq(watcher.running_state, true)
			helpers.assert_eq(_G.ERGOPTI_GESTURE_PRIMER:isEnabled(), true)
			helpers.assert_eq(gestures.stop(), true)
		end)
	end)

	helpers.it("stay off when the user turned them off meanwhile", function()
		with_fixture({}, function(gestures, _, watcher)
			gate().close("test")
			gestures.enable_all()
			helpers.assert_eq(gestures.disable_all(), true)
			gate().open("test")
			helpers.assert_eq(gestures.is_enabled(), false)
			helpers.assert_eq(watcher.start_calls, 0)
		end)
	end)

	helpers.it("release the runtime when the permission is removed, and start again", function()
		with_fixture({}, function(gestures, runtime, watcher)
			helpers.assert_eq(gestures.start(), true)
			gate().close("test")
			helpers.assert_eq(watcher.running_state, false)
			for _, handle in ipairs(runtime.primer_handles) do helpers.assert_eq(handle.running, false) end
			helpers.assert_eq(gestures.is_enabled(), true, "the user's switch is not the permission")
			gate().open("test")
			helpers.assert_eq(watcher.running_state, true)
			helpers.assert_eq(gestures.stop(), true)
		end)
	end)

	helpers.it("wait for the end of a pause when the grant comes during one", function()
		with_fixture({}, function(gestures, _, watcher)
			gate().close("test")
			gestures.enable_all()
			helpers.assert_eq(gestures.suspend(), true)
			gate().open("test")
			helpers.assert_eq(watcher.running_state, false, "a pause stays a pause")
			helpers.assert_eq(gestures.resume(), true)
			helpers.assert_eq(watcher.running_state, true)
			helpers.assert_eq(gestures.stop(), true)
		end)
	end)
end)
