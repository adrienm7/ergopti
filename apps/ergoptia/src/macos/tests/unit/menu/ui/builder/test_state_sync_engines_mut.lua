--- tests/unit/menu/ui/builder/test_state_sync_engines_mut.lua

--- ==============================================================================
--- MODULE: Menu State Sync, Engines
--- DESCRIPTION:
--- States how the menu state sync starts and stops the typing engine, the
--- gestures and the shortcuts, and what it shows when one of them refuses.
--- ==============================================================================

local helpers = require("tests.helpers")

local Fixture = require("tests.support.menu.state_sync_transcript_mut")

local World = require("tests.support.menu.state_sync_world_mut")

local Shared = require("tests.support.menu.state_sync_engines_world_mut")
local with_shortcuts = Shared.with_shortcuts

local STARTED = "info menu_state: Keymap engine start: 250.0 ms."

local ENSURED = "ensure_started synchronize menu state"

-- =================================
-- =================================
-- ======= 1/ Typing Engine ========
-- =================================
-- =================================

helpers.describe("menu state sync: typing engine", function()
	helpers.it("starts the engine of this state and times it", function()
		Fixture.with_state(function(f)
			local keymap = World.keymap(f, { "stop" })
			f.state.keymap = true
			helpers.assert_eq(f.sync(), true)
			helpers.assert_eq(f.lines(), { ENSURED, STARTED })
			helpers.assert_true(rawequal(f.start_ctx.state, f.state))
			helpers.assert_true(rawequal(f.start_ctx.keymap, keymap))
		end)
	end)

	helpers.it("shows Hotstrings off when the engine does not start and keeps the saved value", function()
		Fixture.with_state(function(f)
			World.keymap(f, {})
			f.state.keymap, f.answers.ensure_started = true, false
			local committed, report = f.sync()
			helpers.assert_eq(committed, false)
			helpers.assert_eq(report.failures, { World.failure("hotstrings", "keymap.start", "refused") })
			helpers.assert_eq(report.demotions, { { feature = "hotstrings", key = "keymap", persisted = true, demoted = false } })
			helpers.assert_eq(f.state.keymap, false)
			helpers.assert_eq(f.lines(), { ENSURED, World.refused("hotstrings", "keymap.start", "refused"),
				World.demoted("hotstrings", "OFF", "the typing engine did not start"), STARTED })
		end)
	end)

	helpers.it("resumes an engine left paused while nothing is paused", function()
		local resumed = { ENSURED, STARTED, "keymap.is_processing_paused", "keymap.resume_processing" }
		for _, case in ipairs({
			{ stale = true, lines = resumed },
			{ stale = true, paused = false, lines = { ENSURED, STARTED, "shortcuts.is_paused", resumed[3], resumed[4] } },
			{ stale = true, paused = true, lines = { ENSURED, STARTED, "shortcuts.is_paused" } },
			{ stale = false, lines = { ENSURED, STARTED, "keymap.is_processing_paused" } },
		}) do
			Fixture.with_state(function(f)
				World.keymap(f, { "is_processing_paused", "resume_processing" })
				f.state.keymap = true
				f.answers["keymap.is_processing_paused"] = case.stale
				if case.paused ~= nil then
					with_shortcuts(f, { "is_paused" })
					f.answers["shortcuts.is_paused"] = case.paused
				end
				helpers.assert_eq(f.sync(), true)
				helpers.assert_eq(f.lines(), case.lines)
			end)
		end
	end)

	helpers.it("takes a shortcuts owner without a pause for one that is not paused", function()
		Fixture.with_state(function(f)
			World.keymap(f, { "is_processing_paused" })
			with_shortcuts(f, {})
			f.state.keymap = true
			helpers.assert_eq(f.sync(), true)
			helpers.assert_eq(f.lines(), { ENSURED, STARTED, "keymap.is_processing_paused" })
		end)
	end)

	helpers.it("records a resume that raises", function()
		Fixture.with_state(function(f)
			World.keymap(f, { "is_processing_paused", "resume_processing" })
			f.state.keymap = true
			f.answers["keymap.resume_processing"] = { raises = "boom" }
			local _, report = f.sync()
			helpers.assert_eq(report.failures, { World.failure("hotstrings", "keymap.resume_processing", "boom") })
		end)
	end)

	helpers.it("stops the engine of a state that has Hotstrings off", function()
		Fixture.with_state(function(f)
			World.keymap(f, { "stop" })
			f.state.keymap = false
			local committed, report = f.sync()
			helpers.assert_eq({ committed, report.demotions, f.state.keymap }, { true, {}, false })
			helpers.assert_eq(f.lines(), { "keymap.stop" })
		end)
	end)
end)

helpers.describe("menu state sync: typing engine", function()
	helpers.it("shows Hotstrings on when the engine does not stop", function()
		Fixture.with_state(function(f)
			World.keymap(f, { "stop" })
			f.state.keymap, f.answers["keymap.stop"] = false, 1
			local committed, report = f.sync()
			helpers.assert_eq(committed, false)
			helpers.assert_eq(report.failures, { World.failure("hotstrings", "keymap.stop", "1") })
			helpers.assert_eq(report.demotions, { { feature = "hotstrings", key = "keymap", persisted = false, demoted = true } })
			helpers.assert_eq(f.state.keymap, true)
			helpers.assert_eq(f.lines()[3], World.demoted("hotstrings", "ON", "the typing engine did not stop"))
		end)
	end)
end)





-- ===========================
-- ===========================
-- ======= 2/ Gestures =======
-- ===========================
-- ===========================

--- Gives the sync a gesture owner.
local function with_gestures(f, names)
	local owner = f.owner("gestures", names)
	owner.enable_all, owner.disable_all = f.method("gestures.enable_all"), f.method("gestures.disable_all")
	f.deps.gestures = owner
	return owner
end

helpers.describe("menu state sync: gestures", function()
	helpers.it("applies the actions, the parameters, the overrides, the switch, then the settings", function()
		Fixture.with_state(function(f)
			with_gestures(f, { "set_action", "set_action_parameter", "split_action_parameter_key", "apply_all_overrides",
				"set_mode", "set_sensitivity" })
			f.answers["gestures.split_action_parameter_key"] = function() return "swipe", "open" end
			f.state.gestures = true
			f.saved = { gesture_actions = { tap = "copy" }, gesture_action_parameters = { swipe__open = "https" },
				gesture_modes = { tap = "fast" }, gesture_sensitivities = { swipe = 3 } }
			helpers.assert_eq(f.sync(), true)
			helpers.assert_eq(f.lines(), { "gestures.set_action tap copy", "gestures.split_action_parameter_key swipe__open",
				"gestures.set_action_parameter swipe open https", "gestures.apply_all_overrides", "gestures.enable_all",
				"gestures.set_mode tap fast", "gestures.set_sensitivity swipe 3" })
		end)
	end)

	helpers.it("names each step that raises", function()
		Fixture.with_state(function(f)
			with_gestures(f, { "set_action", "set_action_parameter", "split_action_parameter_key", "apply_all_overrides",
				"set_mode", "set_sensitivity" })
			f.saved = { gesture_actions = { tap = "copy" }, gesture_action_parameters = { swipe__open = "https" },
				gesture_modes = { tap = "fast" }, gesture_sensitivities = { swipe = 3 } }
			local expected = {}
			for index, step in ipairs({ "gestures.set_action", "gestures.set_action_parameter", "gestures.apply_all_overrides",
				"gestures.set_mode", "gestures.set_sensitivity" }) do
				f.answers[step] = { raises = "boom" }
				expected[index] = World.failure("gestures", step, "boom")
			end
			f.answers["gestures.split_action_parameter_key"] = function() return "swipe", "open" end
			local _, report = f.sync()
			helpers.assert_eq(report.failures, expected)
		end)
	end)

	helpers.it("sends no parameter whose key names no binding and action", function()
		for _, split in ipairs({ { nil, nil }, { "swipe", nil }, { nil, "open" }, false }) do
			Fixture.with_state(function(f)
				with_gestures(f, split and { "set_action_parameter", "split_action_parameter_key" } or { "set_action_parameter" })
				f.answers["gestures.split_action_parameter_key"] = split and function() return split[1], split[2] end or nil
				f.saved.gesture_action_parameters = { odd = 1 }
				helpers.assert_eq(f.sync(), true)
				local lines = f.lines()
				helpers.assert_eq({ lines[#lines], #lines }, { "gestures.disable_all", split and 2 or 1 })
			end)
		end
	end)

	helpers.it("skips the settings an owner or a saved table does not have", function()
		Fixture.with_state(function(f)
			with_gestures(f, { "split_action_parameter_key" })
			f.saved = { gesture_actions = { tap = "copy" }, gesture_action_parameters = { swipe__open = 1 },
				gesture_modes = { tap = "fast" }, gesture_sensitivities = { swipe = 3 } }
			helpers.assert_eq(f.sync(), true)
			helpers.assert_eq(f.lines(), { "gestures.disable_all" })
			with_gestures(f, { "set_action", "set_action_parameter", "set_mode", "set_sensitivity" })
			f.saved = { gesture_actions = 5, gesture_action_parameters = 5, gesture_modes = 5, gesture_sensitivities = 5 }
			helpers.assert_eq(f.sync(), true)
			helpers.assert_eq(f.lines(), { "gestures.disable_all" })
			f.deps.gestures = nil
			f.saved = { gesture_actions = { tap = "copy" }, gesture_action_parameters = { swipe__open = 1 } }
			helpers.assert_eq(f.sync(), true)
			helpers.assert_eq(f.lines(), {})
		end)
	end)

	helpers.it("turns them on only for an exact switch", function()
		Fixture.with_state(function(f)
			with_gestures(f, {})
			f.state.gestures = 1
			helpers.assert_eq(f.sync(), true)
			helpers.assert_eq(f.lines(), { "gestures.disable_all" })
		end)
	end)
end)

helpers.describe("menu state sync: gestures", function()
	helpers.it("shows the live posture after a refused switch", function()
		for _, case in ipairs({ { wanted = true, step = "gestures.enable_all", posture = "OFF" },
			{ wanted = false, step = "gestures.disable_all", posture = "ON" } }) do
			Fixture.with_state(function(f)
				with_gestures(f, { "is_enabled" })
				f.state.gestures, f.answers[case.step], f.answers["gestures.is_enabled"] = case.wanted, false, not case.wanted
				local committed, report = f.sync()
				helpers.assert_eq(committed, false)
				helpers.assert_eq(report.failures, { World.failure("gestures", case.step, "false") })
				helpers.assert_eq(report.demotions,
					{ { feature = "gestures", key = "gestures", persisted = case.wanted, demoted = not case.wanted } })
				helpers.assert_eq(report.unsettled, {})
				helpers.assert_eq(f.state.gestures, not case.wanted)
				helpers.assert_eq(f.lines(), { case.step, World.refused("gestures", case.step, "false"), "gestures.is_enabled",
					World.demoted("gestures", case.posture, case.step .. " was refused") })
			end)
		end
	end)

	helpers.it("demotes nothing when the live posture is the saved one", function()
		Fixture.with_state(function(f)
			with_gestures(f, { "is_enabled" })
			f.state.gestures, f.answers["gestures.enable_all"] = true, false
			local committed, report = f.sync()
			helpers.assert_eq({ committed, report.demotions, report.unsettled }, { false, {}, {} })
		end)
	end)

	helpers.it("reports a posture that cannot be read", function()
		for _, case in ipairs({ { answer = 1, detail = "1" }, { answer = { raises = "boom" }, detail = "boom" },
			{ answer = function() error(false, 0) end, detail = "false" } }) do
			Fixture.with_state(function(f)
				with_gestures(f, { "is_enabled" })
				f.state.gestures, f.answers["gestures.enable_all"], f.answers["gestures.is_enabled"] = true, false, case.answer
				local _, report = f.sync()
				helpers.assert_eq(report.unsettled, { { feature = "gestures", step = "gestures.is_enabled", detail = case.detail } })
				helpers.assert_eq(report.demotions, {})
				helpers.assert_eq(f.lines()[4], World.unknown("gestures", "gestures.is_enabled", case.detail))
			end)
		end
	end)
end)
