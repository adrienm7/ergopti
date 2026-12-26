--- tests/unit/keyboard/engine/settings_edit/test_setting_commit.lua

--- ==============================================================================
--- MODULE: Committing One Remap Setting
--- DESCRIPTION:
--- One setting of the keyboard menus is saved, then in force. It is refused,
--- unsaved, whenever the rebuild that follows it would be refused too: the menu
--- would show a choice the keyboard does not follow. A save refused after it
--- wrote the file gives the file back before the next setting is taken.
--- ==============================================================================

local helpers = require("tests.helpers")
package.loaded["tests.support.keyboard.settings_edit_fixture"] = nil
local Fixture = require("tests.support.keyboard.settings_edit_fixture")

local LABEL = "Karabiner setting mutation"
local DELAY = 333

--- Changes the global delay, whose value the desk's user never chose.
local function set_delay(desk)
	return desk.remap.set_tap_hold_timeout(DELAY)
end

--- Asserts the refused setting is neither saved nor in force.
local function assert_refused(desk, name, ...)
	helpers.assert_eq(set_delay(desk), false, name)
	helpers.assert_eq(#desk.saves, 0, name)
	helpers.assert_eq(desk.remap.get_tap_hold_timeout(), Fixture.user_settings().tap_hold_timeout_ms, name)
	if select("#", ...) > 0 then helpers.assert_eq(desk.logged("error", LABEL, ...), 1, name) end
end





helpers.describe("one remap setting", function()
	helpers.it("is saved with the leaf the user set, then in force", function()
		Fixture.with_desk(function(desk)
			helpers.assert_eq(set_delay(desk), true)
			helpers.assert_eq(desk.remap.get_tap_hold_timeout(), DELAY)
			helpers.assert_eq(desk.remap.snapshot_settings(), Fixture.user_settings({ tap_hold_timeout_ms = DELAY }))
			helpers.assert_eq(#desk.saves, 1)
			helpers.assert_eq(desk.saves[1].settings, Fixture.user_settings({ tap_hold_timeout_ms = DELAY }))
			helpers.assert_eq(desk.saves[1].intent, { leaves = { ["tap_holds.timeout_ms"] = true } })
			helpers.assert_nil(desk.saves[1].expected)
			helpers.assert_eq(desk.regenerations, 0, "the menu asks for the rebuild")

			helpers.assert_eq(desk.remap.set_close_other_instances(true), true)
			helpers.assert_eq(desk.remap.get_close_other_instances(), true)
			helpers.assert_nil(desk.saves[2].intent, "a setting of another file names no leaf")
		end)
	end)

	helpers.it("is not in force when its save fails", function()
		Fixture.each({ refused = { false }, truthy = { 1 }, raised = "raise" }, function(desk, name, answer)
			desk.save_answers = { answer }
			helpers.assert_eq(set_delay(desk), false, name)
			helpers.assert_eq(desk.remap.snapshot_settings(), Fixture.user_settings(), name)
			helpers.assert_eq(desk.logged("error", LABEL .. " did not persist"), 1, name)
			helpers.assert_eq(desk.remap.settings_pending(), false, name)
		end)
	end)

	helpers.it("owes nothing when its save succeeded with a receipt", function()
		Fixture.with_desk(function(desk)
			desk.save_answers = { Fixture.published(desk, true) }
			helpers.assert_eq(set_delay(desk), true)
			helpers.assert_eq(desk.remap.settings_pending(), false)
			helpers.assert_eq(desk.files[Fixture.SETTINGS], Fixture.CANDIDATE)
		end)
	end)

	helpers.it("gives back the file a refused save wrote, before the next setting", function()
		Fixture.with_desk(function(desk)
			local free = false
			desk.save_answers = { Fixture.published(desk, false, function()
				if free then return true, nil, true end
				return false, "still locked"
			end) }
			helpers.assert_eq(set_delay(desk), false)
			helpers.assert_eq(desk.remap.settings_pending(), true)
			helpers.assert_eq(set_delay(desk), false)
			helpers.assert_eq(desk.logged("error", LABEL .. " refused during bulk phase 'rollback-persistence'"), 1)
			helpers.assert_eq(#desk.saves, 1)

			free = true
			helpers.assert_eq(set_delay(desk), true, "the click that settles the debt also counts")
			helpers.assert_eq(desk.logged("info", LABEL .. " continues", "'rollback-persistence'"), 1)
			helpers.assert_eq(desk.logged("info", LABEL .. " restored", "candidate-persistence-failed"), 1)
			helpers.assert_eq(desk.files[Fixture.SETTINGS], Fixture.SOURCE)
			helpers.assert_eq(desk.regenerations, 0)
			helpers.assert_eq(desk.remap.settings_pending(), false)
		end)
	end)

	helpers.it("gives the file back at once when it can", function()
		Fixture.with_desk(function(desk)
			desk.save_answers = { Fixture.published(desk, false) }
			helpers.assert_eq(set_delay(desk), false)
			helpers.assert_eq(desk.files[Fixture.SETTINGS], Fixture.SOURCE)
			helpers.assert_eq(desk.remap.settings_pending(), false)
			helpers.assert_eq(desk.remap.snapshot_settings(), Fixture.user_settings())
		end)
	end)
end)

helpers.describe("one remap setting that cannot be built", function()
	helpers.it("is refused when it cannot be worked out", function()
		Fixture.with_desk(function(desk)
			local Binding = require("keyboard.engine.runtime.key_binding")
			local with = Binding.with
			Binding.with = function() error("no such slot") end
			local called, committed = pcall(desk.remap.set_tap_action, Fixture.KEY, "copy")
			Binding.with = with
			helpers.assert_eq({ called, committed }, { true, false })
			helpers.assert_eq(#desk.saves, 0)
			helpers.assert_eq(desk.logged("error", "candidate construction failed", "no such slot"), 1)
		end)
	end)
end)

helpers.describe("one remap setting is refused, unsaved,", function()
	helpers.it("while the lease changes, and taken in every settled phase", function()
		Fixture.each({ "pausing", "resuming", "recovering", "fencing", "stopping" }, function(desk, _, phase)
			desk.calls.lease_phase = phase
			assert_refused(desk, phase, "'" .. phase .. "'")
		end)
		Fixture.with_desk(function(desk)
			desk.calls.activation_blocked = true
			assert_refused(desk, "a pause is asked for", "'active'")
			desk.calls.activation_blocked = false
			for index, phase in ipairs({ "active", "paused", "prepared", "idle", "failed" }) do
				desk.calls.lease_phase = phase
				helpers.assert_eq(desk.remap.set_tap_hold_timeout(DELAY + index), true, phase)
			end
		end)
	end)

	helpers.it("while the lease cannot be read", function()
		local answers = {
			raised = function() error("no controller") end,
			no_phase = function() return nil, { activation_blocked = false } end,
			no_snapshot = function() return "active", nil end,
			unclear_block = function() return "active", {} end,
		}
		Fixture.each(answers, function(desk, name, answer)
			local controller = package.loaded["keyboard.adapters.karabiner.lease_controller"]
			local status = controller.status
			controller.status = answer
			assert_refused(desk, name, "lease status is unavailable")
			controller.status = status
		end)
	end)

	helpers.it("while the pause cannot be read; a paused or switched-off remap takes it", function()
		Fixture.with_desk(function(desk)
			local shortcuts = package.loaded["shortcuts.engine"]
			local is_paused = shortcuts.is_paused
			shortcuts.is_paused = function() error("no script control") end
			assert_refused(desk, "the pause cannot be read")
			helpers.assert_eq(desk.logged("error", LABEL .. " pause-state query"), 1)
			shortcuts.is_paused = is_paused
			desk.calls.set_paused(true)
			desk.calls.lease_phase = "stopping"
			helpers.assert_eq(set_delay(desk), true, "Resume rebuilds from what is saved")
		end)
		Fixture.with_desk(function(desk)
			desk.calls.lease_phase = "stopping"
			helpers.assert_eq(set_delay(desk), true, "nothing is deployed while Karabiner is off")
			helpers.assert_eq(desk.saves[1].settings.enabled, false)
		end, { initially_enabled = false, seed = false })
	end)

	helpers.it("while another edit is deployed, the switch changes or the bridge stops", function()
		local moments = {
			["'candidate-regeneration-pending'"] = function(remap) return remap.clear_all_bindings() end,
			["enabled-state phase 'disabling'"] = function(remap) return remap.set_enabled(false) end,
			["lifecycle is inactive"] = function(remap) return remap.revoke("quit") end,
		}
		for fact, reach in pairs(moments) do
			Fixture.with_desk(function(desk)
				helpers.assert_true(reach(desk.remap), fact)
				desk.saves = {}
				local in_force = desk.remap.get_tap_hold_timeout()
				helpers.assert_eq(set_delay(desk), false, fact)
				helpers.assert_eq(#desk.saves, 0, fact)
				helpers.assert_eq(desk.remap.get_tap_hold_timeout(), in_force, fact)
				helpers.assert_eq(desk.logged("error", LABEL, "refused", fact), 1, fact)
				helpers.assert_true(desk.regenerations <= 1, "the edit under way is not retried")
			end)
		end
	end)
end)

helpers.describe("one remap setting is refused at both ends of the bridge,", function()
	helpers.it("while switching off waits for the installer, and while the bridge starts", function()
		local installer = { run_first_run_wizard = function() return true end, stop = function() return true end }
		Fixture.with_desk(function(desk)
			helpers.assert_true(desk.remap.set_enabled(false))
			assert_refused(desk, "the installer is stopping", "onboarding preflight")
		end, { onboarding_module = installer })
		Fixture.with_desk(function(desk)
			local variables = require("keyboard.adapters.karabiner.ke_variables")
			local register, during = variables.set_recovery_observer, nil
			variables.set_recovery_observer = function(...)
				during = set_delay(desk)
				return register(...)
			end
			helpers.assert_true(desk.remap.init({ expand_path = function(path) return path end }))
			variables.set_recovery_observer = register
			helpers.assert_eq(during, false)
			helpers.assert_eq(#desk.saves, 0)
			helpers.assert_eq(set_delay(desk), true)
		end, { skip_init = true, seed = false })
	end)
end)
