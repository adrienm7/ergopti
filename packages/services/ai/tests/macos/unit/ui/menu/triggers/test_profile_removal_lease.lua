--- tests/unit/ai/ui/menu/triggers/test_profile_removal_lease.lua

--- ==============================================================================
--- MODULE: Profile Removal Lease
--- DESCRIPTION:
--- States the deferred removal a profile deletion owns: the shortcut stops at once,
--- its handle survives until the parent saved, and a parent rollback gives back
--- either that handle or an equal one when macOS already deleted it.
--- ==============================================================================

local helpers = require("tests.helpers")
local Ports = require("tests.support.ai.ui.trigger_ports_fixture")
local with_orchestrator, only = Ports.with_orchestrator, Ports.only

--- Seeds one bound shortcut and opens its deferred removal.
--- @param fixture table Trigger fixture.
--- @param opts table|nil Seed options.
--- @return table lease
--- @return table handle Handle held before the removal.
local function open_lease(fixture, opts)
	local handle = fixture.seed("user_p", {"ctrl"}, "a", opts)
	local lease = fixture.owner.apply_llm_profile_shortcut("user_p", nil, nil, {defer = true})
	helpers.assert_type(lease, "table")
	return lease, handle
end

--- Opens a deferred removal without any other expectation.
--- @param fixture table Trigger fixture.
--- @return table|nil lease
local function defer(fixture)
	return fixture.owner.apply_llm_profile_shortcut("user_p", nil, nil, {defer = true})
end

helpers.describe("deferred profile shortcut removal", function()
	helpers.it("silences now, unsaves on publish and releases on commit", function()
		with_orchestrator({}, function(fixture)
			local lease, handle = open_lease(fixture)
			helpers.assert_eq(fixture.calls(), {"disable h1"})
			helpers.assert_eq(fixture.press(handle), false)
			helpers.assert_eq(fixture.state.llm_profile_shortcuts.user_p.key, "a")
			helpers.assert_eq(lease.commit(), false, "nothing is released before the parent published")
			helpers.assert_eq(lease.finish_rollback(), false, "nothing was restored yet")
			helpers.assert_eq(lease.publish(), true)
			helpers.assert_eq(fixture.state.llm_profile_shortcuts, {})
			helpers.assert_eq(fixture.calls(), {})
			helpers.assert_eq(lease.commit(), true)
			helpers.assert_eq(fixture.calls(), {"disable h1", "unbind h1", "publish user_p none"})

			helpers.assert_eq({lease.publish(), lease.commit(), lease.restore(), lease.finish_rollback()},
				{false, false, false, false})
			helpers.assert_eq(fixture.calls(), {})
			helpers.assert_eq(fixture.state.llm_profile_shortcuts, {}, "a closed lease gives nothing back")
			helpers.assert_eq(fixture.owner.apply_llm_profile_shortcut("user_p", {"ctrl"}, "b"), true,
				"a committed removal admits the next shortcut")
		end)
	end)

	helpers.it("fences every other shortcut change while it is open", function()
		with_orchestrator({}, function(fixture)
			local lease = open_lease(fixture)
			fixture.forget()
			helpers.assert_eq(fixture.owner.apply_llm_profile_shortcut("other", {"ctrl"}, "b"), false)
			helpers.assert_nil(defer(fixture))
			helpers.assert_eq(fixture.owner.apply_configuration({llm_profile_shortcuts = {}}), false)
			helpers.assert_nil(fixture.owner.configuration_snapshot())
			fixture.logs()
			helpers.assert_eq(fixture.owner.restore_shortcuts({}), true)
			helpers.assert_eq(fixture.logs(), {
				"debug: Shortcut snapshot restoration deferred to the active exact transaction owner.",
			})
			helpers.assert_eq(fixture.calls(), {})
			lease.publish()
			helpers.assert_eq(lease.commit(), true)
			helpers.assert_eq(fixture.owner.configuration_snapshot(), {llm_profile_shortcuts = {}})
		end)
	end)

	helpers.it("keeps the lease open until the handle is released", function()
		with_orchestrator({}, function(fixture)
			local lease = open_lease(fixture)
			lease.publish()
			fixture.forget()
			fixture.plan("unbind", false)
			helpers.assert_eq(lease.commit(), false)
			helpers.assert_eq(fixture.calls(), {"disable h1", "unbind h1"})
			helpers.assert_eq(only(fixture.logs(), "error"), {
				"error: Profile shortcut deferred-removal release delete refused: false.",
			})
			helpers.assert_eq(lease.commit(), true)
			helpers.assert_nil(fixture.hks.user_p)
		end)
	end)

	helpers.it("works for a profile without a shortcut", function()
		with_orchestrator({state = {llm_profile_shortcuts = 7}}, function(fixture)
			local lease = defer(fixture)
			helpers.assert_eq(fixture.calls(), {})
			helpers.assert_eq(lease.publish(), true)
			helpers.assert_eq(fixture.state.llm_profile_shortcuts, {})
			helpers.assert_eq(lease.restore(), true)
			helpers.assert_eq(fixture.state.llm_profile_shortcuts, 7)
			helpers.assert_eq(lease.publish(), true)
			helpers.assert_eq(lease.commit(), true)
			helpers.assert_eq(fixture.calls(), {"publish user_p none"})
		end)
	end)
end)

helpers.describe("deferred profile shortcut removal, part 2", function()
	helpers.it("removes only its own profile from the saved shortcuts", function()
		with_orchestrator({}, function(fixture)
			fixture.seed("other", {"ctrl"}, "o")
			local lease = open_lease(fixture)
			lease.publish()
			helpers.assert_eq(fixture.state.llm_profile_shortcuts, {other = {mods = {"ctrl"}, key = "o"}})
		end)
	end)

	helpers.it("opens nothing while an earlier release is owed", function()
		with_orchestrator({}, function(fixture)
			fixture.plan("disable", false)
			fixture.plan("unbind", false, false)
			helpers.assert_nil(fixture.owner.bind_hotkey({"ctrl"}, "k", function() end))
			helpers.assert_nil(defer(fixture))
			helpers.assert_type(defer(fixture), "table")
		end)
	end)

	helpers.it("refuses a request that also names a chord", function()
		with_orchestrator({}, function(fixture)
			helpers.assert_eq(fixture.owner.apply_llm_profile_shortcut("user_p", {"ctrl"}, "a", {defer = true}), false)
			helpers.assert_eq(fixture.calls(), {})
			helpers.assert_eq(fixture.owner.configuration_snapshot(), {llm_profile_shortcuts = {}})
		end)
	end)

	helpers.it("refuses a handle it does not own", function()
		with_orchestrator({}, function(fixture)
			fixture.hks.user_p = {id = "foreign"}
			helpers.assert_nil(defer(fixture))
			helpers.assert_eq(only(fixture.logs(), "error"), {
				"error: Profile shortcut removal refused because 'user_p' has an unowned handle.",
			})
			fixture.hks.user_p = nil
			helpers.assert_type(defer(fixture), "table", "the refusal opened no fence")
		end)
	end)
end)

helpers.describe("deferred removal rollback", function()
	helpers.it("gives the exact handle and preference back", function()
		with_orchestrator({}, function(fixture)
			local lease, handle = open_lease(fixture)
			local shortcuts, preference = fixture.state.llm_profile_shortcuts, fixture.state.llm_profile_shortcuts.user_p
			lease.publish()
			fixture.state.llm_profile_shortcuts = {}
			fixture.forget()
			helpers.assert_eq(lease.restore(), true)
			helpers.assert_eq(fixture.calls(), {"enable h1"})
			helpers.assert_true(fixture.state.llm_profile_shortcuts == shortcuts)
			helpers.assert_true(shortcuts.user_p == preference)
			helpers.assert_nil(fixture.owner.configuration_snapshot(), "the parent still owns the fence")
			helpers.assert_eq(lease.finish_rollback(), true)
			helpers.assert_eq(lease.finish_rollback(), false)
			helpers.assert_eq(fixture.owner.configuration_snapshot(), {
				llm_profile_shortcuts = {user_p = {mods = {"ctrl"}, key = "a", enabled = true}},
			})
			helpers.assert_eq(fixture.press(handle), true)
		end)
	end)

	helpers.it("keeps a silent shortcut silent", function()
		with_orchestrator({}, function(fixture)
			local lease, handle = open_lease(fixture, {silent = true})
			fixture.forget()
			helpers.assert_eq(lease.restore(), true)
			helpers.assert_eq(fixture.calls(), {"disable h1"})
			helpers.assert_eq(lease.finish_rollback(), true)
			helpers.assert_eq(fixture.press(handle), false)
		end)
	end)

	helpers.it("does not finish a rollback whose handle is still refused", function()
		with_orchestrator({}, function(fixture)
			local lease, handle = open_lease(fixture)
			fixture.plan("enable", false)
			helpers.assert_eq(lease.restore(), false)
			helpers.assert_eq(lease.finish_rollback(), false)
			helpers.assert_eq(fixture.press(handle), false)
			helpers.assert_eq(lease.restore(), true)
			helpers.assert_eq(lease.finish_rollback(), true)
			helpers.assert_eq(fixture.press(handle), true)
		end)
	end)

	helpers.it("rebinds an equal chord when macOS already deleted the handle", function()
		with_orchestrator({}, function(fixture)
			local lease = open_lease(fixture)
			lease.publish()
			fixture.plan("unbind", "pending", "pending")
			helpers.assert_eq(lease.commit(), false)
			fixture.forget()

			helpers.assert_eq(lease.restore(), false, "the deletion is not finished")
			helpers.assert_eq(fixture.calls(), {"disable h1", "unbind h1"})
			helpers.assert_eq(only(fixture.logs(), "error"), {
				"error: Profile shortcut rollback release settlement delete refused: false.",
			})
			helpers.assert_eq(fixture.state.llm_profile_shortcuts.user_p.key, "a")

			fixture.plan("bind", false)
			helpers.assert_eq(lease.restore(), false)
			helpers.assert_eq(fixture.calls(), {"disable h1", "unbind h1", "bind Ctrl+A"})

			helpers.assert_eq(lease.restore(), true)
			helpers.assert_eq(fixture.calls(), {"bind Ctrl+A", "disable h2", "publish user_p h2", "enable h2"})
			helpers.assert_eq(lease.restore(), true)
			helpers.assert_eq(fixture.calls(), {"enable h2"}, "the replacement is bound once")
			helpers.assert_eq(lease.finish_rollback(), true)
			helpers.assert_eq(fixture.press(fixture.handles[2]), true)
			helpers.assert_eq(fixture.owner.configuration_snapshot().llm_profile_shortcuts.user_p,
				{mods = {"ctrl"}, key = "a", enabled = true})
		end)
	end)
end)

helpers.describe("deferred removal rollback, part 2", function()
	helpers.it("commits after macOS deleted the handle and no replacement was bound", function()
		with_orchestrator({}, function(fixture)
			local lease = open_lease(fixture)
			lease.publish()
			fixture.plan("unbind", "pending")
			lease.commit()
			fixture.plan("bind", false)
			helpers.assert_eq(lease.restore(), false)
			fixture.forget()
			helpers.assert_eq(lease.publish(), true)
			helpers.assert_eq(lease.commit(), true)
			helpers.assert_eq(fixture.calls(), {"publish user_p none"}, "a released handle is not released twice")
			helpers.assert_eq(fixture.state.llm_profile_shortcuts, {})
		end)
	end)

	helpers.it("settles a rejected replacement before it binds another", function()
		with_orchestrator({}, function(fixture)
			local lease = open_lease(fixture)
			lease.publish()
			fixture.plan("unbind", "pending")
			lease.commit()
			fixture.plan("disable", true, false)
			fixture.plan("unbind", true, false, false)
			helpers.assert_eq(lease.restore(), false)
			fixture.forget()
			helpers.assert_eq(lease.restore(), false)
			helpers.assert_eq(fixture.calls(), {"disable h2", "unbind h2"})
			helpers.assert_eq(lease.restore(), true)
			helpers.assert_eq(fixture.calls(), {
				"disable h2", "unbind h2", "bind Ctrl+A", "disable h3", "publish user_p h3", "enable h3",
			})
		end)
	end)
end)

helpers.describe("deferred removal refused at its first step", function()
	helpers.it("gives the shortcut back and opens no fence", function()
		with_orchestrator({}, function(fixture)
			local handle = fixture.seed("user_p", {"ctrl"}, "a")
			local shortcuts, preference = fixture.state.llm_profile_shortcuts, fixture.state.llm_profile_shortcuts.user_p
			fixture.plan("disable", function()
				shortcuts.user_p = nil
				fixture.state.llm_profile_shortcuts = {}
				return false
			end)
			helpers.assert_nil(defer(fixture))
			helpers.assert_eq(fixture.calls(), {"disable h1", "enable h1"})
			helpers.assert_eq(only(fixture.logs(), "error"), {
				"error: Profile shortcut deferred-removal suspension refused: false.",
			})
			helpers.assert_true(fixture.state.llm_profile_shortcuts == shortcuts)
			helpers.assert_true(shortcuts.user_p == preference)
			helpers.assert_eq(fixture.press(handle), true)
			helpers.assert_type(defer(fixture), "table")
		end)
	end)

	helpers.it("keeps a silent shortcut silent and survives a missing collection", function()
		with_orchestrator({}, function(fixture)
			local handle = fixture.seed("user_p", {"ctrl"}, "a", {silent = true})
			fixture.state.llm_profile_shortcuts = nil
			fixture.plan("disable", false)
			helpers.assert_nil(defer(fixture))
			helpers.assert_eq(fixture.calls(), {"disable h1", "disable h1"})
			helpers.assert_eq(fixture.press(handle), false)
			helpers.assert_nil(fixture.state.llm_profile_shortcuts)
		end)
	end)

	helpers.it("owes the refused give-back to the next request", function()
		with_orchestrator({}, function(fixture)
			local handle = fixture.seed("user_p", {"ctrl"}, "a")
			fixture.plan("disable", false)
			fixture.plan("enable", false, false)
			helpers.assert_nil(defer(fixture))
			helpers.assert_nil(defer(fixture))
			helpers.assert_eq(fixture.calls(), {"disable h1", "enable h1", "enable h1"})
			helpers.assert_eq(fixture.press(handle), false)
			helpers.assert_type(defer(fixture), "table")
			helpers.assert_eq(fixture.calls(), {"enable h1", "disable h1"})
		end)
	end)
end)
