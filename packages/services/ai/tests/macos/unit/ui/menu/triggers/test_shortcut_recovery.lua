--- tests/unit/ai/ui/menu/triggers/test_shortcut_recovery.lua

--- ==============================================================================
--- MODULE: Profile Shortcut Recovery
--- DESCRIPTION:
--- States how a refused step gives the previous chord back, which compensation is
--- owed when the rollback itself is refused, and how the next request settles it.
--- ==============================================================================

local helpers = require("tests.helpers")
local Ports = require("tests.support.ai.ui.trigger_ports_fixture")
local with_orchestrator, only = Ports.with_orchestrator, Ports.only

local LABEL = "Profile LLM shortcut 'user_p'"
local RETRY = "warn: Retrying retained LLM shortcut rollback before a new action."

--- Applies one persisted shortcut change on the shared profile.
--- @param fixture table Trigger fixture.
--- @param key string|nil Requested key, nil to remove.
--- @return boolean committed
local function apply(fixture, key)
	return fixture.owner.apply_llm_profile_shortcut("user_p", key and {"ctrl"} or nil, key)
end

helpers.describe("refused shortcut candidates", function()
	helpers.it("releases a candidate it cannot enable and keeps the old chord", function()
		with_orchestrator({}, function(fixture)
			local old = fixture.seed("user_p", {"ctrl"}, "a")
			fixture.plan("enable", false)
			helpers.assert_eq(apply(fixture, "b"), false)
			helpers.assert_eq(fixture.calls(), {"bind Ctrl+B", "disable h2", "enable h2", "disable h2", "unbind h2"})
			helpers.assert_eq(only(fixture.logs(), "error"), {"error: " .. LABEL .. " candidate activation refused: false."})
			helpers.assert_eq(fixture.press(old), true)
			fixture.forget()
			helpers.assert_eq(apply(fixture, "b"), true)
			helpers.assert_eq(fixture.calls()[1], "bind Ctrl+B")
		end)
	end)

	helpers.it("retries the release of a rejected candidate first", function()
		with_orchestrator({}, function(fixture)
			fixture.plan("enable", false)
			fixture.plan("unbind", false)
			helpers.assert_eq(apply(fixture, "b"), false)
			helpers.assert_eq(only(fixture.logs(), "error")[2], "error: " .. LABEL .. " rejected candidate delete refused: false.")
			fixture.forget()
			helpers.assert_eq(apply(fixture, "c"), true)
			helpers.assert_eq(fixture.calls(), {
				"disable h1", "unbind h1", "bind Ctrl+C", "disable h2", "enable h2", "save", "menu", "publish user_p h2",
			})
		end)
	end)
end)

helpers.describe("shortcut rollback", function()
	helpers.it("gives the old chord back when it cannot be silenced", function()
		with_orchestrator({}, function(fixture)
			local old = fixture.seed("user_p", {"ctrl"}, "a")
			fixture.plan("disable", true, false)
			helpers.assert_eq(apply(fixture, "b"), false)
			helpers.assert_eq(fixture.calls(), {
				"bind Ctrl+B", "disable h2", "enable h2", "disable h1", "disable h2", "unbind h2", "enable h1",
			})
			helpers.assert_eq(only(fixture.logs(), "error"), {"error: " .. LABEL .. " prior-owner suspension refused: false."})
			helpers.assert_eq(fixture.press(old), true)
			helpers.assert_eq(fixture.press(fixture.handles[2]), false)
			helpers.assert_eq(apply(fixture, "b"), true, "a settled rollback admits the next change")
		end)
	end)

	helpers.it("compensates a refused save with the exact old preference", function()
		with_orchestrator({}, function(fixture)
			local old = fixture.seed("user_p", {"ctrl"}, "a")
			local shortcuts = fixture.state.llm_profile_shortcuts
			local preference, compensated = shortcuts.user_p, nil
			fixture.plan("save", function()
				fixture.state.llm_profile_shortcuts = {}
				return "done"
			end, function()
				compensated = fixture.state.llm_profile_shortcuts == shortcuts and shortcuts.user_p == preference
				fixture.state.llm_profile_shortcuts = {}
				return true
			end)
			helpers.assert_eq(apply(fixture, "b"), false)
			helpers.assert_eq(compensated, true, "the compensating save publishes the old preference")
			helpers.assert_true(fixture.state.llm_profile_shortcuts == shortcuts)
			helpers.assert_true(shortcuts.user_p == preference)
			helpers.assert_eq(fixture.calls(), {
				"bind Ctrl+B", "disable h2", "enable h2", "disable h1", "save", "save",
				"disable h2", "unbind h2", "enable h1",
			})
			helpers.assert_eq(only(fixture.logs(), "error", "warn"), {"error: " .. LABEL .. " preference commit refused: done."})
			helpers.assert_eq(fixture.press(old), true)
			helpers.assert_eq(apply(fixture, "b"), true)
		end)
	end)

	helpers.it("compensates a refused menu refresh after the native owners", function()
		with_orchestrator({}, function(fixture)
			local old = fixture.seed("user_p", {"ctrl"}, "a", {silent = true})
			fixture.plan("menu", "throw")
			helpers.assert_eq(apply(fixture, "b"), false)
			helpers.assert_eq(fixture.calls(), {
				"bind Ctrl+B", "disable h2", "enable h2", "disable h1", "save", "menu", "save",
				"disable h2", "unbind h2", "disable h1", "menu",
			})
			helpers.assert_eq(only(fixture.logs(), "error"), {"error: " .. LABEL .. " menu refresh refused: menu exploded <traceback>"})
			helpers.assert_eq(fixture.press(old), false, "a silent chord stays silent after the rollback")
			helpers.assert_eq(apply(fixture, "b"), true)
		end)
	end)

	helpers.it("removes the collection it created when the first save is refused", function()
		with_orchestrator({}, function(fixture)
			fixture.plan("save", "throw")
			helpers.assert_eq(apply(fixture, "a"), false)
			helpers.assert_nil(fixture.state.llm_profile_shortcuts)
			helpers.assert_nil(fixture.hks.user_p)
			helpers.assert_eq(only(fixture.logs(), "error"), {
				"error: " .. LABEL .. " preference commit refused: save exploded <traceback>",
			})
		end)
	end)
end)

helpers.describe("shortcut rollback, part 2", function()
	helpers.it("owes every refused compensation and retries only those", function()
		with_orchestrator({}, function(fixture)
			local old = fixture.seed("user_p", {"ctrl"}, "a")
			fixture.plan("save", true, false, true)
			fixture.plan("menu", false, false, false)
			fixture.plan("enable", true, false, false)
			helpers.assert_eq(apply(fixture, "b"), false)
			helpers.assert_eq(only(fixture.logs(), "error"), {
				"error: " .. LABEL .. " menu refresh refused: false.",
				"error: LLM shortcut preference rollback refused: false.",
				"error: LLM shortcut rollback enable refused: false.",
				"error: LLM shortcut menu rollback refused: false.",
				"error: LLM shortcut rollback remains pending at: preference rollback, native rollback, menu rollback.",
			})
			helpers.assert_eq(fixture.press(old), false, "an unproven chord stays gated")
			helpers.assert_nil(fixture.owner.configuration_snapshot())

			fixture.forget()
			helpers.assert_eq(apply(fixture, "b"), false)
			helpers.assert_eq(fixture.calls(), {"save", "enable h1", "menu"})
			helpers.assert_eq(only(fixture.logs(), "error", "warn"), {
				RETRY,
				"error: LLM shortcut rollback enable refused: false.",
				"error: LLM shortcut menu rollback refused: false.",
				"error: LLM shortcut rollback remains pending at: native rollback, menu rollback.",
			})

			fixture.plan("menu", false)
			helpers.assert_eq(apply(fixture, "b"), false)
			helpers.assert_eq(fixture.calls(), {"enable h1", "menu"})
			fixture.logs()

			helpers.assert_eq(apply(fixture, "b"), true)
			helpers.assert_eq(fixture.calls(), {
				"menu", "bind Ctrl+B", "disable h3", "enable h3", "disable h1", "save", "menu",
				"disable h1", "unbind h1", "publish user_p h3",
			})
			helpers.assert_eq(only(fixture.logs(), "error", "warn"), {RETRY})
			helpers.assert_eq(fixture.press(fixture.handles[3]), true)
			helpers.assert_eq(fixture.owner.configuration_snapshot().llm_profile_shortcuts.user_p.key, "b")
		end)
	end)

	helpers.it("owes the silence of a chord that was not delivering", function()
		with_orchestrator({}, function(fixture)
			fixture.seed("user_p", {"ctrl"}, "a", {silent = true})
			fixture.plan("disable", true, true, true, false)
			fixture.plan("save", false)
			helpers.assert_eq(apply(fixture, "b"), false)
			helpers.assert_eq(only(fixture.logs(), "error"), {
				"error: " .. LABEL .. " preference commit refused: false.",
				"error: LLM shortcut rollback disable refused: false.",
				"error: LLM shortcut rollback remains pending at: native rollback.",
			})
		end)
	end)

	helpers.it("keeps a candidate it cannot release for the next request", function()
		with_orchestrator({}, function(fixture)
			fixture.plan("save", false)
			fixture.plan("unbind", false, true)
			helpers.assert_eq(apply(fixture, "b"), false)
			helpers.assert_eq(only(fixture.logs(), "error")[2], "error: LLM shortcut candidate rollback delete refused: false.")
			helpers.assert_eq(fixture.press(fixture.handles[1]), false)
			fixture.forget()
			helpers.assert_eq(apply(fixture, "c"), true)
			helpers.assert_eq({table.unpack(fixture.calls(), 1, 3)}, {"disable h1", "unbind h1", "bind Ctrl+C"})
		end)
	end)
end)

helpers.describe("shortcut rollback, part 3", function()
	helpers.it("retries the old chord before the candidate and repeats no settled step", function()
		with_orchestrator({}, function(fixture)
			fixture.seed("user_p", {"ctrl"}, "a")
			fixture.plan("menu", false)
			fixture.plan("enable", true, false)
			fixture.plan("unbind", false)
			helpers.assert_eq(apply(fixture, "b"), false)
			fixture.forget()
			helpers.assert_eq(apply(fixture, "a"), true)
			helpers.assert_eq(fixture.calls(), {"enable h1", "disable h2", "unbind h2"})
		end)
	end)

	helpers.it("names the missing publisher and stays closed", function()
		for _, case in ipairs({
			{"save_prefs", " preference commit", "preference"},
			{"update_menu", " menu refresh", "menu"},
		}) do
			with_orchestrator({omit = {case[1]}}, function(fixture)
				helpers.assert_eq(apply(fixture, "a"), false)
				helpers.assert_eq(only(fixture.logs(), "error"), {
					"error: " .. LABEL .. case[2] .. " refused because " .. case[1] .. " is unavailable.",
					"error: LLM shortcut " .. case[3] .. " rollback refused because " .. case[1] .. " is unavailable.",
					"error: LLM shortcut rollback remains pending at: " .. case[3] .. " rollback.",
				})
			end)
		end
	end)
end)

helpers.describe("shortcut release refusal", function()
	helpers.it("rolls the whole change back while the old chord still exists", function()
		with_orchestrator({}, function(fixture)
			local old = fixture.seed("user_p", {"ctrl"}, "a")
			fixture.plan("unbind", false)
			helpers.assert_eq(apply(fixture, "b"), false)
			helpers.assert_eq(fixture.calls(), {
				"bind Ctrl+B", "disable h2", "enable h2", "disable h1", "save", "menu", "disable h1", "unbind h1",
				"save", "disable h2", "unbind h2", "enable h1", "menu",
			})
			helpers.assert_eq(only(fixture.logs(), "error"), {"error: " .. LABEL .. " prior-owner release delete refused: false."})
			helpers.assert_true(fixture.hks.user_p == old)
			helpers.assert_eq(fixture.press(old), true)
			helpers.assert_eq(apply(fixture, "b"), true)
		end)
	end)

	helpers.it("completes the change once macOS finished an acknowledged deletion", function()
		with_orchestrator({}, function(fixture)
			local old = fixture.seed("user_p", {"ctrl"}, "a")
			fixture.plan("unbind", "pending", "pending")
			helpers.assert_eq(apply(fixture, "b"), false)
			helpers.assert_eq(#fixture.calls(), 8, "no compensation runs for a chord that is already gone")
			helpers.assert_eq(fixture.state.llm_profile_shortcuts.user_p.key, "b")
			helpers.assert_eq(fixture.press(fixture.handles[2]), false)
			helpers.assert_eq(fixture.press(old), false)
			fixture.forget()

			helpers.assert_eq(apply(fixture, "b"), false)
			helpers.assert_eq(fixture.calls(), {"disable h1", "unbind h1"})
			helpers.assert_eq(only(fixture.logs(), "error", "warn"), {
				"error: " .. LABEL .. " prior-owner release delete refused: false.",
			}, "an unfinished completion is neither a rollback nor a new request")

			helpers.assert_eq(apply(fixture, "b"), true)
			helpers.assert_eq(fixture.calls(), {"disable h1", "unbind h1", "publish user_p h2"})
			helpers.assert_eq(fixture.press(fixture.handles[2]), true)
			fixture.forget()
			helpers.assert_eq(apply(fixture, "b"), true)
			helpers.assert_eq(fixture.calls(), {}, "the completed change owes nothing")
		end)
	end)

	helpers.it("completes a removal the same way", function()
		with_orchestrator({}, function(fixture)
			fixture.seed("user_p", {"ctrl"}, "a")
			fixture.plan("unbind", "pending")
			helpers.assert_eq(apply(fixture, nil), false)
			fixture.forget()
			helpers.assert_eq(apply(fixture, nil), true)
			helpers.assert_eq(fixture.calls(), {"disable h1", "unbind h1", "publish user_p none"})
			helpers.assert_eq(fixture.owner.configuration_snapshot(), {llm_profile_shortcuts = {}})
		end)
	end)
end)
