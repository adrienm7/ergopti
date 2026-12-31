--- tests/unit/menu/ui/builder/test_state_sync_inputs_mut.lua

--- ==============================================================================
--- MODULE: Menu State Sync Inputs
--- DESCRIPTION:
--- The second half of the engine sync suite: shortcuts, editor, CapsWord and
--- dynamic hotstrings.
--- ==============================================================================

local helpers = require("tests.helpers")

local Fixture = require("tests.support.menu.state_sync_transcript_mut")

local World = require("tests.support.menu.state_sync_world_mut")

local Shared = require("tests.support.menu.state_sync_engines_world_mut")
local with_shortcuts = Shared.with_shortcuts

-- =============================
-- =============================
-- ======= 3/ Shortcuts ========
-- =============================
-- =============================

helpers.describe("menu state sync: shortcuts", function()
	helpers.it("resumes or pauses the bindings, then applies the script control", function()
		for _, case in ipairs({ { on = true, step = "shortcuts.resume_bindings" }, { on = false, step = "shortcuts.pause_bindings" } }) do
			Fixture.with_state(function(f)
				with_shortcuts(f, { "resume_bindings", "pause_bindings", "set_shortcut_action", "set_script_chords_enabled",
					"set_chatgpt_url" })
				f.state.shortcuts, f.state.script_control_enabled, f.state.chatgpt_url = case.on, false, "https://chat"
				f.state.script_control_shortcuts = { enter = "reload" }
				helpers.assert_eq(f.sync(), true)
				helpers.assert_eq(f.lines(), { case.step, "shortcuts.set_shortcut_action enter reload",
					"shortcuts.set_script_chords_enabled false", "shortcuts.set_chatgpt_url https://chat" })
				local steps = { "shortcuts.set_shortcut_action", "shortcuts.set_script_chords_enabled", "shortcuts.set_chatgpt_url" }
				local expected = {}
				for index, step in ipairs(steps) do
					f.answers[step] = { raises = "boom" }
					expected[index] = World.failure("shortcuts", step, "boom")
				end
				local _, report = f.sync()
				helpers.assert_eq(report.failures, expected)
			end)
		end
	end)

	helpers.it("calls a refused layer unknown", function()
		for _, case in ipairs({ { on = true, step = "shortcuts.resume_bindings" }, { on = false, step = "shortcuts.pause_bindings" } }) do
			Fixture.with_state(function(f)
				with_shortcuts(f, { "resume_bindings", "pause_bindings" })
				f.state.shortcuts, f.answers[case.step] = case.on, false
				local committed, report = f.sync()
				helpers.assert_eq(committed, false)
				helpers.assert_eq(report.failures, { World.failure("shortcuts", case.step, "false") })
				helpers.assert_eq(report.unsettled,
					{ { feature = "shortcuts", step = case.step, detail = "the layer may be partially applied" } })
				helpers.assert_eq(f.lines()[3], World.unknown("shortcuts", case.step, "the layer may be partially applied"))
			end)
		end
	end)

	helpers.it("skips script settings that are absent or no settings", function()
		Fixture.with_state(function(f)
			with_shortcuts(f, { "set_shortcut_action", "set_script_chords_enabled" })
			f.state.script_control_shortcuts, f.state.script_control_enabled = 5, 1
			helpers.assert_eq(f.sync(), true)
			helpers.assert_eq(f.lines(), {})
			f.deps.core_mods.shortcuts_mod = nil
			f.state.script_control_shortcuts, f.state.script_control_enabled = { enter = "reload" }, true
			helpers.assert_eq(f.sync(), true)
			with_shortcuts(f, {})
			helpers.assert_eq(f.sync(), true)
			helpers.assert_eq(f.lines(), {})
		end)
	end)

	helpers.it("switches each saved shortcut", function()
		for enabled, step in pairs({ [true] = "shortcuts.enable copy", [false] = "shortcuts.disable copy" }) do
			Fixture.with_state(function(f)
				with_shortcuts(f, { "enable", "disable", "is_enabled" })
				f.saved.shortcut_keys = { copy = enabled }
				local committed, report = f.sync()
				helpers.assert_eq({ committed, report.demotions }, { true, {} })
				helpers.assert_eq(f.lines(), { step })
			end)
		end
	end)
end)

helpers.describe("menu state sync: shortcuts", function()
	helpers.it("shows the live switch of a refused shortcut", function()
		for _, enabled in ipairs({ true, false }) do
			local method = enabled and "shortcuts.enable" or "shortcuts.disable"
			Fixture.with_state(function(f)
				with_shortcuts(f, { "enable", "disable", "is_enabled" })
				f.saved.shortcut_keys = { copy = enabled }
				f.answers[method], f.answers["shortcuts.is_enabled"] = false, not enabled
				local committed, report = f.sync()
				helpers.assert_eq(committed, false)
				helpers.assert_eq(report, { failures = { World.failure("shortcuts", method .. " copy", "false") },
					demotions = { { feature = "shortcuts", key = "shortcut_keys", subkey = "copy", persisted = enabled,
						demoted = not enabled } }, unsettled = {}, repairs = {} })
				helpers.assert_eq(f.lines(), { method .. " copy", World.refused("shortcuts", method .. " copy", "false"),
					"shortcuts.is_enabled copy" })
				f.answers["shortcuts.is_enabled"] = enabled
				_, report = f.sync()
				helpers.assert_eq({ report.demotions, report.unsettled }, { {}, {} })
			end)
		end
	end)

	helpers.it("reports a shortcut whose switch cannot be read", function()
		for _, case in ipairs({ { answer = 1, detail = "1" }, { answer = { raises = "boom" }, detail = "boom" },
			{ answer = function() error(false, 0) end, detail = "false" } }) do
			Fixture.with_state(function(f)
				with_shortcuts(f, { "enable", "is_enabled" })
				f.saved.shortcut_keys = { copy = true }
				f.answers["shortcuts.enable"], f.answers["shortcuts.is_enabled"] = false, case.answer
				local _, report = f.sync()
				helpers.assert_eq(report.unsettled,
					{ { feature = "shortcuts", step = "shortcuts.is_enabled copy", detail = case.detail } })
				helpers.assert_eq(report.demotions, {})
			end)
		end
	end)

	helpers.it("switches no shortcut without an owner or a saved table", function()
		Fixture.with_state(function(f)
			f.saved.shortcut_keys = { copy = true }
			helpers.assert_eq(f.sync(), true)
			with_shortcuts(f, { "enable" })
			f.saved.shortcut_keys = 5
			helpers.assert_eq(f.sync(), true)
			helpers.assert_eq(f.lines(), {})
		end)
	end)

	helpers.it("lets the star slot read an exact pause and pause debt", function()
		Fixture.with_state(function(f)
			with_shortcuts(f, { "configure_star_slot", "is_paused", "has_bindings_pause_debt" })
			local slot
			f.answers["shortcuts.configure_star_slot"] = function(options) slot = options; return true end
			helpers.assert_eq(f.sync(), true)
			helpers.assert_eq(f.lines(), { "shortcuts.configure_star_slot {inhibited=<function> paused=<function>}" })
			for answer, expected in pairs({ [true] = true, [false] = false, [1] = false }) do
				f.answers["shortcuts.is_paused"], f.answers["shortcuts.has_bindings_pause_debt"] = answer, nil
				helpers.assert_eq({ slot.paused(), slot.inhibited() }, { expected, true })
				f.answers["shortcuts.is_paused"], f.answers["shortcuts.has_bindings_pause_debt"] = nil, answer
				helpers.assert_eq({ slot.paused(), slot.inhibited() }, { true, expected })
			end
			f.answers["shortcuts.configure_star_slot"] = false
			local _, report = f.sync()
			helpers.assert_eq(report.failures, { World.failure("shortcuts", "shortcuts.configure_star_slot", "false") })
		end)
	end)
end)





-- =================================================
-- =================================================
-- ======= 4/ Editor, CapsWord And User Code =======
-- =================================================
-- =================================================

helpers.describe("menu state sync: editor", function()
	helpers.it("sends the editor its options", function()
		Fixture.with_state(function(f)
			local methods = { "set_trigger_char", "set_default_section", "set_close_on_add", "set_display" }
			f.deps.hotstring_editor = f.owner("hotstring_editor", methods)
			f.state.trigger_char, f.state.custom_default_section, f.state.custom_close_on_add = "*", "mine", false
			f.state.custom_editor_view, f.state.custom_editor_side_form = "text", false
			helpers.assert_eq(f.sync(), true)
			helpers.assert_eq(f.lines(), { "hotstring_editor.set_trigger_char *", "hotstring_editor.set_default_section mine",
				"hotstring_editor.set_close_on_add false", "hotstring_editor.set_display text false" })
			local expected = {}
			for index, method in ipairs(methods) do
				f.answers["hotstring_editor." .. method] = { raises = "boom" }
				expected[index] = World.failure("hotstring_editor", "hotstring_editor." .. method, "boom")
			end
			local _, report = f.sync()
			helpers.assert_eq(report.failures, expected)
		end)
	end)
end)

helpers.describe("menu state sync: CapsWord", function()
	--- Gives the sync a CapsWord owner with its four state keys.
	local function with_capsword(f)
		f.deps.core_mods.capsword_auto_off = f.owner("capsword", { "apply_state" },
			{ IDLE_KEY = "idle", TERMINATORS_KEY = "ends", POINTER_KEY = "pointer", KEYS_KEY = "keys" })
	end

	helpers.it("hands over a state that holds any of its settings", function()
		for _, key in ipairs({ "idle", "ends", "pointer", "keys" }) do
			Fixture.with_state(function(f)
				with_capsword(f)
				f.state[key] = false
				local received
				f.answers["capsword.apply_state"] = function(state) received = state; return true end
				helpers.assert_eq(f.sync(), true)
				helpers.assert_true(rawequal(received, f.state))
				f.answers["capsword.apply_state"] = false
				local _, report = f.sync()
				helpers.assert_eq(report.failures, { World.failure("shortcuts", "capsword_auto_off.apply_state", "false") })
			end)
		end
	end)

	helpers.it("leaves the settings in force for a state without them", function()
		Fixture.with_state(function(f)
			with_capsword(f)
			helpers.assert_eq(f.sync(), true)
			helpers.assert_eq(f.lines(), {})
		end)
	end)
end)

helpers.describe("menu state sync: dynamic hotstrings", function()
	local METHODS = { "set_trigger_char", "set_user_code_time_activation", "set_user_code_enabled", "enable", "disable" }

	helpers.it("sends the trigger, the user code settings and the personal information switch", function()
		for on, step in pairs({ [true] = "dyn_hot.enable", [false] = "dyn_hot.disable" }) do
			Fixture.with_state(function(f)
				f.deps.core_mods.dyn_hot_mod = f.owner("dyn_hot", METHODS)
				f.state.trigger_char, f.state.personal_info = "*", on
				f.state.dynamichotstrings_user_code_time_activation_seconds = 4
				f.state.dynamichotstrings_user_code_enabled = false
				helpers.assert_eq(f.sync(), true)
				helpers.assert_eq(f.lines(), { "dyn_hot.set_trigger_char *", "dyn_hot.set_user_code_time_activation 4",
					"dyn_hot.set_user_code_enabled false", step })
				f.answers["dyn_hot.set_trigger_char"], f.answers[step] = { raises = "boom" }, { raises = "boom" }
				f.answers["dyn_hot.set_user_code_time_activation"], f.answers["dyn_hot.set_user_code_enabled"] = 1, false
				local _, report = f.sync()
				helpers.assert_eq(report.failures, {
					World.failure("hotstrings", "dyn_hot_mod.set_trigger_char", "boom"),
					World.failure("programmable hotstrings", "dyn_hot.set_user_code_time_activation", "1"),
					World.failure("programmable hotstrings", "dyn_hot.set_user_code_enabled", "false"),
					World.failure("personal_info", step, "boom"),
				})
			end)
		end
	end)

	helpers.it("sends no user code setting the state does not hold", function()
		Fixture.with_state(function(f)
			f.deps.core_mods.dyn_hot_mod = f.owner("dyn_hot", METHODS)
			f.state.dynamichotstrings_user_code_enabled = 1
			helpers.assert_eq(f.sync(), true)
			helpers.assert_eq(f.lines(), { "dyn_hot.set_trigger_char nil", "dyn_hot.disable" })
			f.deps.core_mods.dyn_hot_mod = {}
			helpers.assert_eq(f.sync(), true)
			f.state.personal_info = true
			helpers.assert_eq(f.sync(), true)
			helpers.assert_eq(f.lines(), {})
		end)
	end)
end)
