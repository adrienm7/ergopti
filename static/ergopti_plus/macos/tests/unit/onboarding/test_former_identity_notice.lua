--- tests/unit/onboarding/test_former_identity_notice.lua

--- ==============================================================================
--- MODULE: Former Identity Notice
--- DESCRIPTION:
--- The 1.1.x to 1.2.0 rename: the launcher's flag shows the permission notice
--- exactly once, and a boot without the flag shows nothing.
--- ==============================================================================

local helpers = require("tests.helpers")
local Notice = require("onboarding.engine.former_identity_notice")

local function deps_with(flag, notify)
	local state = { settings = { [Notice.SETTING_KEY] = flag }, shown = {} }
	state.deps = {
		get = function(key) return state.settings[key] end,
		clear = function(key) state.settings[key] = nil end,
		notify = notify or function(message, body, kind)
			state.shown[#state.shown + 1] = { message = message, body = body, kind = kind }
			return true
		end,
		text = function(key) return "text:" .. key end,
	}
	return state
end

helpers.describe("former identity notice (rename-ergoptia-macos-regrant)", function()
	helpers.it("reads the launcher's flag name from the shared identifiers", function()
		local Identifiers = require("core.text.engine.identifiers")
		helpers.assert_eq(Notice.SETTING_KEY, Identifiers.macos_notifications.former_identity_notice_setting)
	end)

	helpers.it("shows the notice once when the launcher set the flag", function()
		local state = deps_with(true)
		helpers.assert_true(Notice.run(state.deps))
		helpers.assert_eq(#state.shown, 1)
		helpers.assert_eq(state.shown[1].message, "text:startup.former_identity_regrant")
		helpers.assert_nil(state.settings[Notice.SETTING_KEY], "the flag is cleared")
		helpers.assert_eq(Notice.run(state.deps), false, "a reload shows nothing")
		helpers.assert_eq(#state.shown, 1)
	end)

	helpers.it("shows nothing without the flag", function()
		local state = deps_with(nil)
		helpers.assert_eq(Notice.run(state.deps), false)
		helpers.assert_eq(#state.shown, 0)
	end)

	helpers.it("a refused or raising notification never comes back at the next boot", function()
		for _, notify in ipairs({ function() return false, "refused" end, function() error("boom") end }) do
			local state = deps_with(true, notify)
			helpers.assert_eq(Notice.run(state.deps), false)
			helpers.assert_nil(state.settings[Notice.SETTING_KEY])
		end
	end)
end)
