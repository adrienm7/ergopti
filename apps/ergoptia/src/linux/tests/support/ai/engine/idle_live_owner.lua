--- tests/support/ai/engine/idle_live_owner.lua

--- ==============================================================================
--- MODULE: Idle Live Owner
--- DESCRIPTION:
--- Runs a test body against a genuine, idle prediction engine and puts every
--- loaded module back afterwards.
--- ==============================================================================

local M = {}

local helpers = require("tests.helpers")

--- Binds the actual idle live owner without replacing the profile/save collaborators.
--- Every native owner is fresh; all module identities/absence are journaled.
--- @param settings table The profile settings module the engine must capture.
--- @param body function Called with the initialized engine.
function M.with_idle_live_owner(settings, body)
	local journal = {}
	for name, value in pairs(package.loaded) do journal[name] = value end
	local owner
	local ok, err = xpcall(function()
		for _, name in ipairs({ "ai.engine.prediction.engine", "ai.engine.settings.profiles", "ai.engine.settings.settings" }) do
			package.loaded[name] = nil
		end
		owner = require("ai.engine.prediction.engine")
		helpers.assert_true(rawequal(require("ai.engine.settings.profile_settings"), settings),
			"the native engine captures the actual fixture profile owner")
		helpers.assert_nil(owner.init(), "fresh native initialization retains its original nil receipt")
		helpers.assert_type(owner.get_live, "function")
		helpers.assert_type(owner.set_live, "function")
		helpers.assert_nil(owner.get_live(), "the genuine initialized fixture starts with no temporary override")
		helpers.assert_eq(owner.set_live(nil), true, "the actual idle stop owner acknowledges exact nil")
		helpers.assert_nil(owner.get_live(), "idle acknowledgment cannot introduce a temporary override")
		body(owner)
	end, debug.traceback)
	local cleaned, cleanup_err = pcall(function()
		if owner then
			helpers.assert_eq(owner.stop_runtime(), true, "the fresh engine retains no native runtime debt")
			helpers.assert_eq(owner.runtime_pending(), false)
			helpers.assert_nil(owner.get_live(), "profile-only fixture actions cannot start live mode")
		end
	end)
	-- This journal also removes dependencies introduced by the genuine engine.
	for name in pairs(package.loaded) do if journal[name] == nil then package.loaded[name] = nil end end
	for name, value in pairs(journal) do package.loaded[name] = value end
	if not ok then error(err, 0) end
	if not cleaned then error(cleanup_err, 0) end
end

return M
