--- tests/unit/onboarding/test_former_identity_notice.lua

--- ==============================================================================
--- MODULE: Former Identity Notice
--- DESCRIPTION:
--- The 1.1.x to 1.2.0 rename: the launcher's flag shows the permission notice
--- exactly once, and a boot without the flag shows nothing. A rename the
--- launcher could not do is told once, with the path and the reason
--- (field report 2026-12-18: the app kept its former bundle name with no word).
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
		format = function(key, ...) return "text:" .. key .. ":" .. table.concat({ ... }, "|") end,
		bundle_path = function() return "/Applications/Former.app" end,
	}
	return state
end

helpers.describe("former identity notice (rename-ergoptia-macos-regrant)", function()
	helpers.it("reads the launcher's flag name from the shared identifiers", function()
		local Identifiers = require("core.text._generated.identifiers")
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

	helpers.it("leaves the explanation to the component's update message when it covers it", function()
		for run, key in pairs({ [Notice.run] = Notice.SETTING_KEY, [Notice.run_engine_rename] = Notice.ENGINE_RENAME_KEY }) do
			local state = deps_with(nil)
			state.settings[key] = true
			state.deps.covered = function() return true end
			helpers.assert_true(run(state.deps), "the permissions assistant still opens")
			helpers.assert_eq(#state.shown, 0, "one message, not two")
			helpers.assert_nil(state.settings[key], "the flag is cleared")
		end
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

	helpers.it("a refused rename is told once with the path, the new name and the reason (former-bundle-rename-told)",
		function()
		local Identifiers = require("core.text._generated.identifiers")
		helpers.assert_eq(Notice.RENAME_FAILURE_KEY, Identifiers.macos_notifications.former_bundle_rename_failure_setting)
		local state = deps_with(nil)
		state.settings[Notice.RENAME_FAILURE_KEY] = "Permission denied"
		helpers.assert_true(Notice.run_rename_failure(state.deps))
		helpers.assert_eq(state.shown[1].message,
			"text:startup.former_bundle_rename_failed:/Applications/Former.app|"
				.. Identifiers.app.bundle .. "|Permission denied")
		helpers.assert_eq(state.shown[1].kind, "warning")
		helpers.assert_nil(state.settings[Notice.RENAME_FAILURE_KEY], "the reason is cleared")
		helpers.assert_eq(Notice.run_rename_failure(state.deps), false, "a reload shows nothing")
		helpers.assert_eq(#state.shown, 1)
	end)
end)

helpers.describe("renamed engine notice (TODO 2026-12-21 runtime names)", function()
	helpers.it("reads the launcher's flag name from the shared identifiers", function()
		local Identifiers = require("core.text._generated.identifiers")
		helpers.assert_eq(Notice.ENGINE_RENAME_KEY, Identifiers.macos_notifications.engine_rename_notice_setting)
	end)

	helpers.it("shows the notice once when the launcher set the flag", function()
		local state = deps_with(nil)
		state.settings[Notice.ENGINE_RENAME_KEY] = true
		helpers.assert_true(Notice.run_engine_rename(state.deps))
		helpers.assert_eq(#state.shown, 1)
		helpers.assert_eq(state.shown[1].message, "text:startup.engine_renamed_regrant")
		helpers.assert_nil(state.settings[Notice.ENGINE_RENAME_KEY], "the flag is cleared")
		helpers.assert_eq(Notice.run_engine_rename(state.deps), false, "a reload shows nothing")
		helpers.assert_eq(Notice.run(state.deps), false, "the former identity notice stays separate")
		helpers.assert_eq(#state.shown, 1)
	end)

	helpers.it("a refused or raising notification never comes back at the next boot", function()
		for _, notify in ipairs({ function() return false, "refused" end, function() error("boom") end }) do
			local state = deps_with(nil, notify)
			state.settings[Notice.ENGINE_RENAME_KEY] = true
			helpers.assert_eq(Notice.run_engine_rename(state.deps), false)
			helpers.assert_nil(state.settings[Notice.ENGINE_RENAME_KEY])
		end
	end)
end)
