--- tests/unit/ai/ui/menu/triggers/test_shortcut_transitions.lua

--- ==============================================================================
--- MODULE: Profile Shortcut Transitions
--- DESCRIPTION:
--- States the ordered port calls of every accepted profile shortcut change, the
--- changes that need none, and the malformed ones refused before any port.
--- The recovery of a refused step lives in test_shortcut_recovery.lua.
--- ==============================================================================

local helpers = require("tests.helpers")
local Ports = require("tests.support.ai.ui.trigger_ports_fixture")
local with_orchestrator, only = Ports.with_orchestrator, Ports.only

helpers.describe("profile shortcut transitions", function()
	helpers.it("binds, saves and refreshes the menu before the first press counts", function()
		with_orchestrator({}, function(fixture)
			local during = {}
			fixture.plan("save", function()
				during.press = fixture.press(fixture.handles[1])
				during.saved = table.concat(fixture.state.llm_profile_shortcuts.user_p.mods, "+")
				during.nested = fixture.owner.apply_llm_profile_shortcut("other", {"ctrl"}, "z")
				during.snapshot = fixture.owner.configuration_snapshot() == nil
				return true
			end)
			helpers.assert_eq(fixture.owner.apply_llm_profile_shortcut("user_p", {"control", "shift"}, " B "), true)
			helpers.assert_eq(during, {
				press = false, saved = "shift+ctrl", nested = false, snapshot = true,
			})
			helpers.assert_eq(fixture.calls(), {
				"bind Ctrl+Shift+B", "disable h1", "enable h1", "save", "menu", "publish user_p h1",
			})
			helpers.assert_eq(fixture.logs(), {
				"debug: apply_llm_profile_shortcut('user_p', mods=control+shift, key= B ) -> normalized=shift+ctrl+b",
				"debug: apply_llm_profile_shortcut('other', mods=ctrl, key=z) -> normalized=ctrl+z",
				"error: Profile LLM shortcut 'other' refused while another exact shortcut transaction is unsettled.",
				"debug: Profile LLM shortcut 'user_p' committed.",
			})
			helpers.assert_eq(fixture.press(fixture.handles[1]), true)
			helpers.assert_eq(fixture.calls(), {
				"reset", "profile user_p", "predict true user_p", "profile basic",
			})
			helpers.assert_eq(fixture.logs()[1], "debug: Profile shortcut triggered: 'user_p'")
		end)
	end)

	helpers.it("silences the old chord first and releases it last", function()
		with_orchestrator({}, function(fixture)
			local old = fixture.seed("user_p", {"ctrl"}, "a")
			local late
			fixture.plan("save", function() late = fixture.press(old); return true end)
			helpers.assert_eq(fixture.owner.apply_llm_profile_shortcut("user_p", nil, "b"), true)
			helpers.assert_eq(late, false)
			helpers.assert_eq(fixture.calls(), {
				"bind Ctrl+B", "disable h2", "enable h2", "disable h1", "save", "menu",
				"disable h1", "unbind h1", "publish user_p h2",
			})
			helpers.assert_eq(fixture.state.llm_profile_shortcuts, {user_p = {mods = {"ctrl"}, key = "b"}})
			helpers.assert_eq(fixture.press(old), false)
			fixture.logs()
			helpers.assert_eq(fixture.owner.activate_hotkey(old), false)
			helpers.assert_eq(fixture.logs(), {"error: Cannot activate an unowned LLM hotkey handle."})
		end)
	end)

	helpers.it("removes a shortcut and its saved chord", function()
		with_orchestrator({}, function(fixture)
			fixture.seed("user_p", {"ctrl"}, "a")
			helpers.assert_eq(fixture.owner.apply_llm_profile_shortcut("user_p", nil, nil), true)
			helpers.assert_eq(fixture.calls(), {
				"disable h1", "save", "menu", "disable h1", "unbind h1", "publish user_p none",
			})
			helpers.assert_eq(fixture.logs()[1],
				"debug: apply_llm_profile_shortcut('user_p', mods=nil, key=nil) -> normalized=nil")
			helpers.assert_eq(fixture.state.llm_profile_shortcuts, {})
			helpers.assert_eq(fixture.owner.apply_llm_profile_shortcut("user_p", nil, nil), true)
			helpers.assert_eq(fixture.calls(), {}, "removing an absent shortcut writes nothing")
		end)
	end)
end)

helpers.describe("profile shortcut transitions, part 2", function()
	helpers.it("releases a bound chord whose preference is already gone", function()
		with_orchestrator({}, function(fixture)
			fixture.seed("user_p", {"ctrl"}, "a")
			fixture.state.llm_profile_shortcuts = {}
			helpers.assert_eq(fixture.owner.apply_llm_profile_shortcut("user_p", nil, nil, {persist = false}), true)
			helpers.assert_eq(fixture.calls(), {"disable h1", "disable h1", "unbind h1", "publish user_p none"})
			fixture.state.llm_profile_shortcuts = 7
			helpers.assert_eq(fixture.owner.apply_llm_profile_shortcut("user_p", nil, nil), true)
			helpers.assert_eq(fixture.calls(), {}, "an unreadable collection holds no shortcut to remove")
		end)
	end)

	helpers.it("neither saves nor refreshes a runtime-only change", function()
		with_orchestrator({}, function(fixture)
			helpers.assert_eq(fixture.owner.apply_llm_profile_shortcut("user_p", {"ctrl"}, "a", {persist = false}), true)
			helpers.assert_eq(fixture.calls(), {"bind Ctrl+A", "disable h1", "enable h1", "publish user_p h1"})
			helpers.assert_eq(fixture.state.llm_profile_shortcuts, {user_p = {mods = {"ctrl"}, key = "a"}})
		end)
	end)

	helpers.it("publishes a silent or inactive shortcut without delivering it", function()
		for index, case in ipairs({
			{{silent = true}, {"bind Ctrl+A", "disable h1", "publish user_p h1"}},
			{{activate = false}, {"bind Ctrl+A", "disable h1", "save", "menu", "publish user_p h1"}},
			{"persist", {"bind Ctrl+A", "disable h1", "enable h1", "save", "menu", "publish user_p h1"}},
		}) do
			with_orchestrator({}, function(fixture)
				helpers.assert_eq(fixture.owner.apply_llm_profile_shortcut("user_p", {"ctrl"}, "a", case[1]), true)
				helpers.assert_eq(fixture.calls(), case[2])
				helpers.assert_eq(fixture.press(fixture.handles[1]), index == 3)
			end)
		end
	end)

	helpers.it("reuses the bound handle when the chord did not change", function()
		with_orchestrator({}, function(fixture)
			local handle = fixture.seed("user_p", {"alt", "ctrl"}, "a")
			local apply = fixture.owner.apply_llm_profile_shortcut
			helpers.assert_eq(apply("user_p", {"ctrl", "alt"}, "A"), true)
			helpers.assert_eq(fixture.calls(), {})
			helpers.assert_eq(apply("user_p", {"ctrl", "alt"}, "a", {silent = true}), true)
			helpers.assert_eq(fixture.calls(), {"disable h1"})
			helpers.assert_eq(fixture.press(handle), false)
			fixture.plan("disable", false)
			fixture.logs()
			helpers.assert_eq(apply("user_p", {"ctrl", "alt"}, "a", {silent = true}), false)
			helpers.assert_eq(only(fixture.logs(), "error"), {
				"error: Profile LLM shortcut 'user_p' existing-owner suspension refused: false.",
			})
			fixture.calls()
			helpers.assert_eq(apply("user_p", {"ctrl", "alt"}, "a"), true)
			helpers.assert_eq(fixture.calls(), {"enable h1"})
			helpers.assert_eq(fixture.press(handle), true)
		end)
	end)
end)

helpers.describe("profile shortcut transitions, part 3", function()
	helpers.it("rebinds when the saved chord differs from the requested one in any part", function()
		for index, saved in ipairs({
			{mods = {"alt", "ctrl"}, key = "b"},
			{mods = {"alt"}, key = "a"},
			{mods = {"alt", "ctrl", "shift"}, key = "a"},
			{mods = {"alt", "shift"}, key = "a"},
			{mods = "ctrl", key = "a"},
			{mods = 7, key = "a"},
			7,
		}) do
			with_orchestrator({}, function(fixture)
				fixture.seed("user_p", {"ctrl", "alt"}, "a")
				fixture.state.llm_profile_shortcuts.user_p = saved
				helpers.assert_eq(fixture.owner.apply_llm_profile_shortcut(
					"user_p", {"ctrl", "alt"}, "a", {persist = false}), true)
				helpers.assert_eq(fixture.calls(), {
					"bind Ctrl+Alt+A", "disable h2", "enable h2", "disable h1",
					"disable h1", "unbind h1", "publish user_p h2",
				}, "case " .. index)
				helpers.assert_eq(#fixture.state.llm_profile_shortcuts.user_p.mods, 2)
			end)
		end
	end)

	helpers.it("creates the shortcut collection when the preference holds none", function()
		with_orchestrator({state = {llm_profile_shortcuts = 7}}, function(fixture)
			helpers.assert_eq(fixture.owner.apply_llm_profile_shortcut("user_p", {"ctrl"}, "a"), true)
			helpers.assert_eq(fixture.state.llm_profile_shortcuts, {user_p = {mods = {"ctrl"}, key = "a"}})
		end)
	end)
end)

helpers.describe("profile shortcuts with the AI off", function()
	helpers.it("saves the choice once and binds nothing", function()
		with_orchestrator({state = {llm_enabled = false}}, function(fixture)
			helpers.assert_eq(fixture.owner.apply_llm_profile_shortcut("user_p", {"ctrl"}, "a"), true)
			helpers.assert_eq(fixture.calls(), {"save", "menu", "publish user_p none"})
			helpers.assert_eq(fixture.state.llm_profile_shortcuts, {user_p = {mods = {"ctrl"}, key = "a"}})
			helpers.assert_eq(fixture.owner.apply_llm_profile_shortcut("user_p", {"ctrl"}, "a"), true)
			helpers.assert_eq(fixture.calls(), {})
			helpers.assert_eq(fixture.owner.apply_llm_profile_shortcut("user_p", nil, nil), true)
			helpers.assert_eq(fixture.calls(), {"save", "menu", "publish user_p none"})
			helpers.assert_eq(fixture.state.llm_profile_shortcuts, {})
		end)
	end)

	helpers.it("releases a chord still bound even when the preference is unchanged", function()
		with_orchestrator({}, function(fixture)
			fixture.seed("user_p", {"ctrl"}, "a")
			fixture.state.llm_enabled = false
			helpers.assert_eq(fixture.owner.apply_llm_profile_shortcut("user_p", {"ctrl"}, "a", {persist = false}), true)
			helpers.assert_eq(fixture.calls(), {"disable h1", "disable h1", "unbind h1", "publish user_p none"})
			helpers.assert_eq(fixture.state.llm_profile_shortcuts, {user_p = {mods = {"ctrl"}, key = "a"}})
		end)
	end)

	helpers.it("binds a saved chord that has no handle once the AI is on", function()
		with_orchestrator({state = {llm_profile_shortcuts = {user_p = {mods = {"ctrl"}, key = "a"}}}}, function(fixture)
			helpers.assert_eq(fixture.owner.apply_llm_profile_shortcut("user_p", {"ctrl"}, "a", {persist = false}), true)
			helpers.assert_eq(fixture.calls()[1], "bind Ctrl+A")
		end)
	end)
end)

helpers.describe("refused profile shortcut requests", function()
	helpers.it("refuses a malformed request before any port", function()
		for index, case in ipairs({
			{"", {"ctrl"}, "a"},
			{7, {"ctrl"}, "a"},
			{"user_p", {"hyper"}, "a", "warn: Profile shortcut refused malformed modifiers or key."},
			{"user_p", {"ctrl"}, "", "warn: Profile shortcut refused malformed modifiers or key."},
			{"user_p", {"ctrl"}, 7, "warn: Profile shortcut refused malformed modifiers or key."},
			{"user_p", {"ctrl"}, "  ", "warn: Profile shortcut refused invalid chord."},
		}) do
			with_orchestrator({}, function(fixture)
				helpers.assert_eq(fixture.owner.apply_llm_profile_shortcut(case[1], case[2], case[3]), false,
					"case " .. index)
				helpers.assert_eq(fixture.calls(), {})
				helpers.assert_eq(fixture.logs(), {case[4]})
			end)
		end
	end)

	helpers.it("commits nothing when even a silent chord cannot be bound", function()
		with_orchestrator({}, function(fixture)
			fixture.plan("bind", false)
			helpers.assert_eq(fixture.owner.apply_llm_profile_shortcut("user_p", {"ctrl"}, "a", {silent = true}), false)
			helpers.assert_eq(fixture.calls(), {"bind Ctrl+A"})
			helpers.assert_nil(fixture.state.llm_profile_shortcuts)
		end)
	end)

	helpers.it("answers false when the registrar cannot silence the bound chord", function()
		with_orchestrator({}, function(fixture)
			fixture.seed("user_p", {"ctrl"}, "a")
			package.loaded["platform.input.hotkey_registrar"].setEnabled = nil
			helpers.assert_eq(fixture.owner.apply_llm_profile_shortcut("user_p", {"ctrl"}, "a", {silent = true}), false)
		end)
	end)

	helpers.it("refuses to replace a handle it does not own", function()
		with_orchestrator({}, function(fixture)
			local foreign = {id = "foreign"}
			fixture.hks.user_p = foreign
			helpers.assert_eq(fixture.owner.apply_llm_profile_shortcut("user_p", {"ctrl"}, "a"), false)
			helpers.assert_eq(fixture.calls(), {})
			helpers.assert_true(fixture.hks.user_p == foreign)
			helpers.assert_eq(only(fixture.logs(), "error"), {
				"error: Profile LLM shortcut 'user_p' refused because its exact handle is not owned.",
			})
		end)
	end)
end)
