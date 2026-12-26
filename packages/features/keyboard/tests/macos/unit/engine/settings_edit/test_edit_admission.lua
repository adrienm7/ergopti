--- tests/unit/keyboard/engine/settings_edit/test_edit_admission.lua

--- ==============================================================================
--- MODULE: When A Remap Edit Is Admitted
--- DESCRIPTION:
--- Every command that changes several keyboard settings goes through one owner.
--- It refuses while the bridge starts, stops or switches, and says which: the
--- menu shows that reason. With Karabiner off the edit is saved and waits.
--- ==============================================================================

local helpers = require("tests.helpers")
package.loaded["tests.support.keyboard.settings_edit_fixture"] = nil
local Fixture = require("tests.support.keyboard.settings_edit_fixture")

--- Every command, with the name its log lines carry and the settings it counts.
local COMMANDS = {
	{ "Clear tap/hold binding", 1, function(remap, on_done) return remap.clear_tap_hold_binding(Fixture.KEY, on_done) end },
	{ "Clear modifier combo", 1, function(remap, on_done) return remap.clear_combo_binding(Fixture.COMBO, on_done) end },
	{ "Clear-all bindings", 3, function(remap, on_done) return remap.clear_all_bindings(on_done) end },
	{ "Clear-all bindings", 2, function(remap, on_done) return remap.clear_tap_hold_bindings(on_done) end },
	{ "Reset-to-defaults", 3, function(remap, on_done) return remap.reset_to_defaults(on_done) end },
	{ "Reset-to-defaults", 2, function(remap, on_done) return remap.reset_tap_holds_to_defaults(on_done) end },
	{ "Remap scope", 2, function(remap, on_done)
		return remap.apply_scope({ scope = "tap_holds", mode = "clear", backup_path = "/remap/backup" }, on_done)
	end },
}
local COPY = { "Tap-to-combo propagation", 1, function(remap, on_done) return remap.copy_tap_actions_to_combos(on_done) end }

--- Every command refused in one state answers with the same reason.
local function assert_all_refused(desk, reason, fact)
	local commands = { COPY, table.unpack(COMMANDS) }
	for _, command in ipairs(commands) do
		local on_done, received = desk.outcomes()
		desk.log = {}
		helpers.assert_eq(command[3](desk.remap, on_done), false, command[1])
		Fixture.assert_outcome(received, { false, reason, 0 }, command[1])
		helpers.assert_eq(desk.logged("error", command[1], fact), 1, command[1])
	end
	helpers.assert_eq(#desk.saves, 0)
	helpers.assert_eq(desk.regenerations, 0)
end





helpers.describe("the commands that edit several remap settings", function()
	helpers.it("are refused before the bridge started and while it starts", function()
		Fixture.with_desk(function(desk)
			assert_all_refused(desk, "not-initialized", "")
			local variables = require("keyboard.adapters.karabiner.ke_variables")
			local register, during = variables.set_recovery_observer, false
			variables.set_recovery_observer = function(...)
				assert_all_refused(desk, "lifecycle-inactive", "lifecycle is inactive")
				during = true
				return register(...)
			end
			helpers.assert_true(desk.remap.init({ expand_path = function(path) return path end }))
			variables.set_recovery_observer = register
			helpers.assert_true(during)
		end, { skip_init = true, seed = false })
	end)

	helpers.it("are refused while the bridge switches off", function()
		Fixture.with_desk(function(desk)
			helpers.assert_true(desk.remap.set_enabled(false))
			assert_all_refused(desk, "enabled-transition-in-progress", "enabled-state phase 'disabling'")
		end)
		local installer = { run_first_run_wizard = function() return true end, stop = function() return true end }
		Fixture.with_desk(function(desk)
			helpers.assert_true(desk.remap.set_enabled(false))
			assert_all_refused(desk, "enabled-transition-in-progress", "onboarding preflight")
		end, { onboarding_module = installer })
	end)

	helpers.it("are refused once the bridge stops", function()
		Fixture.with_desk(function(desk)
			helpers.assert_true(desk.remap.revoke("quit"))
			assert_all_refused(desk, "shutdown-in-progress", "lifecycle is inactive")
			desk.calls.finish_stop(true)
			helpers.assert_true(desk.remap.teardown_local())
			for _, command in ipairs(COMMANDS) do
				local on_done, received = desk.outcomes()
				helpers.assert_eq(command[3](desk.remap, on_done), false, command[1])
				helpers.assert_eq(received[1][1], false, command[1])
			end
			helpers.assert_eq(#desk.saves, 0)
		end)
	end)

	helpers.it("are refused while another edit is being deployed", function()
		Fixture.with_desk(function(desk)
			helpers.assert_true(desk.remap.clear_all_bindings())
			desk.saves, desk.regenerations = {}, 0
			assert_all_refused(desk, "bulk-settings-busy", "'candidate-regeneration-pending'")
		end)
	end)

	helpers.it("are named in the log when their caller fails, and settle all the same", function()
		Fixture.each(COMMANDS, function(desk, _, command)
			desk.regenerate_answers = { function(on_done) on_done(true, "ready"); return true end }
			helpers.assert_true(command[3](desk.remap, function() error("the window closed") end), command[1])
			helpers.assert_eq(desk.logged("error", command[1], "the window closed"), 1)
			helpers.assert_eq(desk.remap.settings_pending(), false, command[1])
		end)
	end)
end)

helpers.describe("the remap edits nothing can deploy yet", function()
	helpers.it("are saved for later while Ergopti does not use Karabiner", function()
		Fixture.with_desk(function(desk)
			desk.seed({ enabled = false })
			for _, command in ipairs(COMMANDS) do
				local on_done, received = desk.outcomes()
				desk.saves, desk.log = {}, {}
				helpers.assert_true(desk.remap.restore_settings(Fixture.user_settings({ enabled = false })))
				desk.saves, desk.log = {}, {}
				helpers.assert_eq(command[3](desk.remap, on_done), true, command[1])
				Fixture.assert_outcome(received, { true, "persisted-integration-off", command[2] }, command[1])
				helpers.assert_eq(#desk.saves, 1, command[1])
				helpers.assert_eq(desk.saves[1].settings.enabled, false, command[1])
				helpers.assert_eq(desk.logged("info", command[1] .. " persisted",
					"when Ergopti uses Karabiner again"), 1, command[1])
				helpers.assert_eq(desk.remap.settings_pending(), false, command[1])
				desk.files["/remap/backup"] = nil
			end
			helpers.assert_eq(desk.regenerations, 0)
		end, { initially_enabled = false, seed = false })
	end)

	helpers.it("are saved for later until Ergopti's own Karabiner is admitted", function()
		local owners = {
			{ owner = nil, saved = true },
			{ owner = { admitted = function() return false end }, saved = true },
			{ owner = { admitted = function() return true end }, saved = false },
		}
		for index, case in ipairs(owners) do
			Fixture.with_desk(function(desk)
				desk.remap._owned.selected = function() return true end
				desk.remap._owned.owner = case.owner
				local on_done, received = desk.outcomes()
				helpers.assert_eq(desk.remap.clear_all_bindings(on_done), true, tostring(index))
				helpers.assert_eq(desk.remap.settings_pending(), not case.saved, tostring(index))
				helpers.assert_eq(desk.regenerations, case.saved and 0 or 1, tostring(index))
				if not case.saved then return helpers.assert_eq(#received, 0) end
				Fixture.assert_outcome(received, { true, "persisted-owned-runtime-not-admitted", 3 }, tostring(index))
				helpers.assert_eq(desk.logged("info", "Clear-all bindings persisted",
					"own Karabiner runtime is admitted"), 1)
			end)
		end
	end)
end)
