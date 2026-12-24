--- tests/unit/ai/ui/menu/triggers/test_shortcut_sets.lua

--- ==============================================================================
--- MODULE: Profile Shortcut Sets
--- DESCRIPTION:
--- States what the owner does with the whole shortcut set: arming at the switch-on,
--- disarming at the switch-off, restoring a saved snapshot, and capturing or
--- reapplying the native configuration.
--- ==============================================================================

local helpers = require("tests.helpers")
local Ports = require("tests.support.ai.ui.trigger_ports_fixture")
local with_orchestrator, only = Ports.with_orchestrator, Ports.only

local A, B, C = {mods = {"ctrl"}, key = "a"}, {mods = {"ctrl"}, key = "b"}, {mods = {"alt"}, key = "c"}

helpers.describe("arming profile shortcuts", function()
	helpers.it("binds the saved shortcuts of known profiles in id order", function()
		with_orchestrator({state = {
			llm_user_profiles = {true, {}, {id = 7}, {id = "mine", label = "Mine"}},
			llm_profile_shortcuts = {mine = A, advanced = B, basic = C, stranger = {mods = {"ctrl"}, key = "s"}, [7] = A},
		}}, function(fixture)
			helpers.assert_eq(fixture.owner.arm_shortcuts(), true)
			helpers.assert_eq(fixture.calls(), {
				"bind Ctrl+B", "disable h1", "enable h1", "publish advanced h1",
				"bind Alt+C", "disable h2", "enable h2", "publish basic h2",
				"bind Ctrl+A", "disable h3", "enable h3", "publish mine h3",
			})
			helpers.assert_eq(only(fixture.logs(), "info"), {"info: AI profile shortcuts armed: 3 bound."})
			helpers.assert_eq(fixture.press(fixture.hks.basic), true)
		end)
	end)

	helpers.it("binds the other shortcuts when one is refused or malformed", function()
		for _, broken in ipairs({A, true, {mods = {"ctrl"}, key = ""}, {mods = {"ctrl"}, key = 7}}) do
			with_orchestrator({state = {llm_profile_shortcuts = {advanced = broken, basic = C}}}, function(fixture)
				if broken == A then fixture.plan("bind", false) end
				helpers.assert_eq(fixture.owner.arm_shortcuts(), false)
				helpers.assert_nil(fixture.hks.advanced)
				helpers.assert_true(fixture.hks.basic ~= nil)
				helpers.assert_eq(only(fixture.logs(), "info", "warn"), {"info: AI profile shortcuts armed: 1 bound."})
			end)
		end
	end)

	helpers.it("has nothing to bind without saved shortcuts or profiles", function()
		with_orchestrator({}, function(fixture)
			helpers.assert_eq(fixture.owner.arm_shortcuts(), true)
			helpers.assert_eq(fixture.logs(), {"info: AI profile shortcuts armed: 0 bound."})
			package.loaded["ai.engine"].BUILTIN_PROFILES = nil
			fixture.state.llm_user_profiles = 7
			fixture.state.llm_profile_shortcuts = {basic = A}
			helpers.assert_eq(fixture.owner.arm_shortcuts(), true)
			helpers.assert_eq(fixture.calls(), {})
		end)
	end)

	helpers.it("refuses to arm with the AI off or a malformed collection", function()
		with_orchestrator({state = {llm_enabled = false, llm_profile_shortcuts = {basic = A}}}, function(fixture)
			helpers.assert_eq(fixture.owner.arm_shortcuts(), false)
			fixture.state.llm_enabled = true
			fixture.state.llm_profile_shortcuts = 7
			helpers.assert_eq(fixture.owner.arm_shortcuts(), false)
			helpers.assert_eq(fixture.calls(), {})
			helpers.assert_eq(fixture.logs(), {
				"error: AI profile shortcuts cannot be armed while the AI is off.",
				"warn: Cannot arm malformed profile shortcut collection.",
			})
		end)
	end)
end)

helpers.describe("disarming profile shortcuts", function()
	helpers.it("releases every chord in id order and keeps the saved ones", function()
		with_orchestrator({}, function(fixture)
			fixture.seed("basic", {"ctrl"}, "a")
			fixture.seed("advanced", {"ctrl"}, "b")
			helpers.assert_eq(fixture.owner.disarm_shortcuts(), true)
			helpers.assert_eq(fixture.calls(), {
				"disable h2", "disable h2", "unbind h2", "publish advanced none",
				"disable h1", "disable h1", "unbind h1", "publish basic none",
			})
			helpers.assert_eq(fixture.state.llm_profile_shortcuts, {basic = A, advanced = B})
			helpers.assert_eq(only(fixture.logs(), "info"), {"info: AI profile shortcuts disarmed: 2 released."})
			helpers.assert_eq(fixture.owner.disarm_shortcuts(), true)
			helpers.assert_eq(fixture.logs(), {"info: AI profile shortcuts disarmed: 0 released."})
		end)
	end)

	helpers.it("reports the chord it could not release and frees the others", function()
		with_orchestrator({}, function(fixture)
			fixture.seed("advanced", {"ctrl"}, "b")
			fixture.seed("basic", {"ctrl"}, "a")
			fixture.plan("unbind", false)
			helpers.assert_eq(fixture.owner.disarm_shortcuts(), false)
			helpers.assert_true(fixture.hks.advanced ~= nil)
			helpers.assert_nil(fixture.hks.basic)
			helpers.assert_eq(only(fixture.logs(), "info"), {"info: AI profile shortcuts disarmed: 1 released."})
		end)
	end)

	helpers.it("releases a chord whose saved shortcut is unreadable", function()
		for _, saved in ipairs({7, {basic = 7}, {}}) do
			with_orchestrator({}, function(fixture)
				fixture.seed("basic", {"ctrl"}, "a")
				fixture.state.llm_profile_shortcuts = saved
				helpers.assert_eq(fixture.owner.disarm_shortcuts(), true)
				helpers.assert_nil(fixture.hks.basic)
				helpers.assert_true(fixture.handles[1].released)
			end)
		end
	end)
end)

helpers.describe("restoring a saved shortcut set", function()
	helpers.it("adds, replaces and removes without saving", function()
		with_orchestrator({}, function(fixture)
			fixture.seed("basic", {"ctrl"}, "a")
			fixture.seed("advanced", {"ctrl"}, "b")
			helpers.assert_eq(fixture.owner.restore_shortcuts({llm_profile_shortcuts = {advanced = C}}), true)
			helpers.assert_eq(fixture.calls(), {
				"disable h1", "disable h1", "unbind h1", "publish basic none",
				"bind Alt+C", "disable h3", "enable h3", "disable h2", "disable h2", "unbind h2", "publish advanced h3",
			})
			helpers.assert_eq(fixture.state.llm_profile_shortcuts, {advanced = C})
			helpers.assert_eq(fixture.owner.restore_shortcuts({}), true, "a snapshot without shortcuts removes them")
			helpers.assert_nil(fixture.hks.advanced)
			helpers.assert_eq(fixture.state.llm_profile_shortcuts, {})
		end)
	end)

	helpers.it("reports a removal or a binding that was refused", function()
		with_orchestrator({}, function(fixture)
			fixture.seed("basic", {"ctrl"}, "a")
			fixture.plan("unbind", false)
			helpers.assert_eq(fixture.owner.restore_shortcuts({}), false)
			helpers.assert_true(fixture.hks.basic ~= nil)
			fixture.plan("bind", false)
			helpers.assert_eq(fixture.owner.restore_shortcuts({llm_profile_shortcuts = {basic = B}}), false)
			helpers.assert_eq(fixture.state.llm_profile_shortcuts, {basic = A})
			for _, broken in ipairs({true, {mods = {"ctrl"}}, {mods = {"ctrl"}, key = ""}}) do
				fixture.forget()
				helpers.assert_eq(fixture.owner.restore_shortcuts({llm_profile_shortcuts = {basic = broken}}), false)
				helpers.assert_eq(fixture.calls(), {})
				helpers.assert_eq(fixture.logs(), {}, "an unreadable entry is skipped, not applied")
			end
		end)
	end)

	helpers.it("refuses a snapshot it cannot read or while a rollback is owed", function()
		with_orchestrator({}, function(fixture)
			helpers.assert_eq(fixture.owner.restore_shortcuts(nil), false)
			helpers.assert_eq(fixture.logs(), {})
			helpers.assert_eq(fixture.owner.restore_shortcuts({llm_profile_shortcuts = 7}), false)
			helpers.assert_eq(fixture.logs(), {"warn: Profile shortcut snapshot refused malformed shortcut collection."})
			fixture.plan("disable", false)
			fixture.plan("unbind", false, false)
			helpers.assert_nil(fixture.owner.bind_hotkey({"ctrl"}, "k", function() end))
			helpers.assert_eq(fixture.owner.restore_shortcuts({}), false)
			helpers.assert_eq(fixture.owner.restore_shortcuts({}), true)
		end)
	end)
end)

helpers.describe("native shortcut configuration", function()
	helpers.it("captures detached chords with their delivery state", function()
		with_orchestrator({}, function(fixture)
			fixture.seed("basic", {"ctrl"}, "a")
			fixture.seed("advanced", {"ctrl"}, "b", {silent = true})
			local expected = {llm_profile_shortcuts = {
				basic = {mods = {"ctrl"}, key = "a", enabled = true},
				advanced = {mods = {"ctrl"}, key = "b", enabled = false},
			}}
			local snapshot = fixture.owner.configuration_snapshot()
			helpers.assert_eq(snapshot, expected)
			snapshot.llm_profile_shortcuts.basic.mods[1] = "alt"
			helpers.assert_eq(fixture.owner.configuration_snapshot(), expected)
			fixture.hks.mine = {id = "foreign"}
			helpers.assert_nil(fixture.owner.configuration_snapshot(), "an unowned handle cannot be captured")
		end)
	end)

	helpers.it("reapplies chords and delivery states and drops the rest", function()
		with_orchestrator({}, function(fixture)
			fixture.seed("stale", {"ctrl"}, "s")
			fixture.seed("dropped", {"ctrl"}, "d")
			helpers.assert_eq(fixture.owner.apply_configuration({llm_profile_shortcuts = {
				basic = {mods = {"ctrl"}, key = "a", enabled = true},
				advanced = {mods = {"ctrl"}, key = "b", enabled = false},
				raw = {mods = {"alt"}, key = "c"},
				dropped = false,
			}}), true)
			helpers.assert_eq(fixture.owner.configuration_snapshot(), {llm_profile_shortcuts = {
				basic = {mods = {"ctrl"}, key = "a", enabled = true},
				advanced = {mods = {"ctrl"}, key = "b", enabled = false},
				raw = {mods = {"alt"}, key = "c", enabled = true},
			}})
			for _, call in ipairs(fixture.calls()) do helpers.assert_true(call ~= "save" and call ~= "menu") end
			helpers.assert_true(fixture.handles[1].released and fixture.handles[2].released)
		end)
	end)

	helpers.it("refuses a configuration it cannot read, bind or prove", function()
		with_orchestrator({}, function(fixture)
			local apply = fixture.owner.apply_configuration
			helpers.assert_eq(apply(nil), false)
			helpers.assert_eq(apply({}), false)
			helpers.assert_eq(apply({llm_profile_shortcuts = {basic = 7}}), false)
			helpers.assert_eq(fixture.calls(), {})
			helpers.assert_eq(fixture.logs(), {}, "an unreadable entry is not taken for a removal")
			fixture.plan("bind", false)
			helpers.assert_eq(apply({llm_profile_shortcuts = {basic = A}}), false)
			fixture.plan("disable", false)
			fixture.plan("unbind", false, false)
			helpers.assert_nil(fixture.owner.bind_hotkey({"ctrl"}, "k", function() end))
			fixture.calls()
			helpers.assert_eq(apply({llm_profile_shortcuts = {}}), false)
			helpers.assert_eq(fixture.calls(), {"disable h1", "unbind h1"})
			helpers.assert_eq(apply({llm_profile_shortcuts = {}}), true)
			local under_prediction
			fixture.plan("predict", function() under_prediction = apply({llm_profile_shortcuts = {}}) end)
			helpers.assert_eq(fixture.owner.trigger_prediction_with_profile("basic"), true)
			helpers.assert_eq(under_prediction, false, "a transient profile proves no configuration")
		end)
	end)
end)
