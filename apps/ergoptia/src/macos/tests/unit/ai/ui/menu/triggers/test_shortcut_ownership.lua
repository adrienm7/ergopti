--- tests/unit/ai/ui/menu/triggers/test_shortcut_ownership.lua

--- ==============================================================================
--- MODULE: Profile Shortcut Ownership
--- DESCRIPTION:
--- A chord that something else re-enabled during a change still ends in the
--- state the change owes it, a saved shortcut without modifiers is not taken for
--- the requested one, and an owed rollback comes before a new configuration.
--- ==============================================================================

local helpers = require("tests.helpers")
local Ports = require("tests.support.ai.ui.trigger_ports_fixture")
local with_orchestrator = Ports.with_orchestrator

--- Opens the deferred removal of a bound shortcut and re-enables its handle.
--- @param fixture table Trigger fixture.
--- @param opts table|nil Seed options.
--- @return table lease
--- @return table handle
local function reenabled_lease(fixture, opts)
	local handle = fixture.seed("user_p", {"ctrl"}, "a", opts)
	local lease = fixture.owner.apply_llm_profile_shortcut("user_p", nil, nil, {defer = true})
	helpers.assert_eq(fixture.owner.activate_hotkey(handle), true)
	fixture.forget()
	return lease, handle
end

helpers.describe("shortcut re-enabled during its removal", function()
	helpers.it("goes silent when it is released", function()
		with_orchestrator({}, function(fixture)
			local lease, handle = reenabled_lease(fixture)
			lease.publish()
			helpers.assert_eq(lease.commit(), true)
			helpers.assert_eq(fixture.press(handle), false, "a late press after the release does nothing")
		end)
	end)

	helpers.it("returns to its silence when it was not delivering", function()
		with_orchestrator({}, function(fixture)
			local lease, handle = reenabled_lease(fixture, {silent = true})
			helpers.assert_eq(lease.restore(), true)
			helpers.assert_eq(fixture.press(handle), false)
		end)
	end)

	helpers.it("stays gated when its native state is not proven", function()
		with_orchestrator({}, function(fixture)
			local lease, handle = reenabled_lease(fixture)
			fixture.plan("enable", false)
			helpers.assert_eq(lease.restore(), false)
			helpers.assert_eq(fixture.press(handle), false)
		end)
	end)
end)

helpers.describe("saved shortcut and owed rollback", function()
	helpers.it("rewrites a saved shortcut that lost its modifiers", function()
		with_orchestrator({}, function(fixture)
			fixture.seed("user_p", {"ctrl"}, "a")
			fixture.state.llm_profile_shortcuts.user_p = {key = "a"}
			helpers.assert_eq(fixture.owner.apply_llm_profile_shortcut("user_p", {"ctrl"}, "a"), true)
			helpers.assert_eq(fixture.state.llm_profile_shortcuts.user_p, {mods = {"ctrl"}, key = "a"})
			helpers.assert_eq(fixture.calls(), {
				"bind Ctrl+A", "disable h2", "enable h2", "disable h1", "save", "menu",
				"disable h1", "unbind h1", "publish user_p h2",
			})
		end)
	end)

	helpers.it("refuses a configuration while a rollback is owed", function()
		with_orchestrator({}, function(fixture)
			fixture.seed("user_p", {"ctrl"}, "a")
			fixture.plan("save", false, false)
			helpers.assert_eq(fixture.owner.apply_llm_profile_shortcut("user_p", {"ctrl"}, "b"), false)
			fixture.forget()
			helpers.assert_eq(fixture.owner.apply_configuration({llm_profile_shortcuts = {}}), false)
			helpers.assert_eq(fixture.calls(), {}, "the configuration starts no native work")
			helpers.assert_true(fixture.hks.user_p ~= nil)
		end)
	end)
end)
