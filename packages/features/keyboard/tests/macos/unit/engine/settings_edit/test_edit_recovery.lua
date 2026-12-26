--- tests/unit/keyboard/engine/settings_edit/test_edit_recovery.lua

--- ==============================================================================
--- MODULE: Recovering From A Failed Remap Edit
--- DESCRIPTION:
--- A failed edit whose settings could not be put back at once stays owned: it
--- is retried before the next edit, on demand and before the bridge stops. Each
--- retry takes up the step that failed, never an earlier one, and the bridge
--- refuses to stop or reload while the user's settings are still owed.
--- ==============================================================================

local helpers = require("tests.helpers")
package.loaded["tests.support.keyboard.settings_edit_fixture"] = nil
local Fixture = require("tests.support.keyboard.settings_edit_fixture")

local LABEL = "Clear-all bindings"

local function deploys(on_done)
	on_done(true, "ready")
	return true
end

local function loses_worker(on_done)
	on_done(false, "worker-lost")
	return true
end

--- Clears every binding and leaves the user's settings owed at one step.
--- @param desk table
--- @param step string "save" or "deploy": what could not be put back.
--- @return table received The caller's outcomes.
local function fail_at(desk, step)
	desk.save_answers = step == "save" and { { true }, { false } } or {}
	desk.regenerate_answers = { loses_worker, step == "deploy" and loses_worker or nil }
	local on_done, received = desk.outcomes()
	helpers.assert_true(desk.remap.clear_all_bindings(on_done))
	Fixture.assert_outcome(received, { false, "worker-lost", 3 })
	helpers.assert_eq(desk.remap.settings_pending(), true)
	desk.saves, desk.regenerations, desk.log = {}, 0, {}
	return received
end





helpers.describe("the settings a failed edit still owes", function()
	helpers.it("are retried from the step that failed", function()
		for step, saves in pairs({ save = 1, deploy = 0 }) do
			Fixture.with_desk(function(desk)
				local received = fail_at(desk, step)
				desk.regenerate_answers = { deploys }
				helpers.assert_eq(desk.remap.retry_settings_recovery(), true, step)
				helpers.assert_eq(#desk.saves, saves, step)
				helpers.assert_eq(desk.regenerations, 1, step)
				helpers.assert_eq(desk.remap.settings_pending(), false, step)
				helpers.assert_eq(desk.remap.snapshot_settings(), Fixture.user_settings(), step)
				helpers.assert_eq(#received, 1, step)
				helpers.assert_eq(desk.logged("warn", "Retrying", LABEL .. " inverse"), step == "save" and 2 or 1, step)
				helpers.assert_eq(desk.remap.retry_settings_recovery(), true, "nothing is owed any more")
				helpers.assert_eq(desk.regenerations, 1, step)
			end)
		end
	end)

	helpers.it("stay owed while their save or their deploy fails again", function()
		Fixture.with_desk(function(desk)
			fail_at(desk, "save")
			desk.save_answers = { { false } }
			helpers.assert_eq(desk.remap.retry_settings_recovery(), false)
			helpers.assert_eq(desk.logged("error", LABEL .. " inverse did not persist"), 1)
			helpers.assert_eq(desk.regenerations, 0, "nothing is deployed before the save")
			desk.regenerate_answers = { loses_worker }
			helpers.assert_eq(desk.remap.retry_settings_recovery(), false)
			helpers.assert_eq(desk.logged("error", LABEL, "remains pending", "worker-lost"), 1)
			helpers.assert_eq(#desk.saves, 2)
			helpers.assert_eq(desk.remap.retry_settings_recovery(), false, "the deploy is under way")
			helpers.assert_eq(desk.remap.retry_settings_recovery(), false)
			helpers.assert_eq(desk.regenerations, 2, "one deploy at a time")
			helpers.assert_eq(#desk.saves, 2, "what is saved is not saved again")
			desk.terminals[#desk.terminals](true, "ready")
			helpers.assert_eq(desk.remap.settings_pending(), false)
		end)
	end)

	helpers.it("keep an edit under way out of the retry", function()
		Fixture.with_desk(function(desk)
			helpers.assert_true(desk.remap.clear_all_bindings())
			helpers.assert_eq(desk.remap.retry_settings_recovery(), false)
			helpers.assert_eq(desk.regenerations, 1)
			helpers.assert_eq(#desk.saves, 1)
			local on_done, received = desk.outcomes()
			helpers.assert_eq(desk.remap.reset_to_defaults(on_done), false)
			Fixture.assert_outcome(received, { false, "bulk-settings-busy", 0 })
			helpers.assert_eq(desk.logged("error", "Reset-to-defaults refused", "'candidate-regeneration-pending'"), 1)
			desk.terminals[1](true, "ready")
			helpers.assert_eq(desk.remap.settings_pending(), false)
		end)
	end)

	helpers.it("are put back before the next edit, which then runs", function()
		for _, step in ipairs({ "save", "deploy" }) do
			Fixture.with_desk(function(desk)
				fail_at(desk, step)
				desk.regenerate_answers = { deploys, deploys }
				local on_done, received = desk.outcomes()
				helpers.assert_true(desk.remap.reset_to_defaults(on_done), step)
				Fixture.assert_outcome(received, { true, "ready", 3 }, step)
				helpers.assert_eq(desk.logged("info", "Reset-to-defaults continues", "'rollback-"), 1, step)
				helpers.assert_eq(desk.remap.get_tap_action(Fixture.KEY), "copy", step)
			end)
		end
	end)
end)

helpers.describe("the settings a failed edit still owes, in special states,", function()
	helpers.it("wait for Resume when the script is paused", function()
		Fixture.with_desk(function(desk)
			local received = fail_at(desk, "deploy")
			desk.regenerate_answers = { function(on_done) on_done(false, "script-paused"); return false end }
			helpers.assert_eq(desk.remap.retry_settings_recovery(), true)
			helpers.assert_eq(desk.remap.settings_pending(), false)
			helpers.assert_eq(#received, 1)
			helpers.assert_eq(desk.logged("info", LABEL .. " inverse persisted", "when the script resumes",
				"persisted-script-paused"), 1)
		end)
	end)

	helpers.it("report the first failure once a paused script takes them over", function()
		Fixture.with_desk(function(desk)
			desk.regenerate_answers = { loses_worker, function(on_done) on_done(false, "script-paused"); return false end }
			local on_done, received = desk.outcomes()
			helpers.assert_true(desk.remap.clear_all_bindings(on_done))
			Fixture.assert_outcome(received, { false, "worker-lost", 3 })
			helpers.assert_eq(desk.remap.settings_pending(), false)
		end)
	end)

	helpers.it("rewrite an unreadable file again when the edit was allowed to", function()
		Fixture.with_desk(function(desk)
			desk.save_answers = { { true }, { false }, { true } }
			desk.regenerate_answers = { loses_worker, deploys }
			helpers.assert_true(desk.remap.reset_to_defaults())
			helpers.assert_eq(desk.remap.retry_settings_recovery(), true)
			for index = 1, 3 do helpers.assert_eq(desk.saves[index].overwrite, true, tostring(index)) end
			helpers.assert_eq(#desk.saves, 3)
		end)
	end)
end)

helpers.describe("stopping the bridge while settings are owed", function()
	local BOUNDARIES = {
		{ name = "revocation", stop = function(remap, on_done) return remap.revoke("quit", on_done) end },
		{ name = "teardown", stop = function(remap) return remap.teardown_local() end },
	}

	helpers.it("puts them back first, then stops", function()
		for _, step in ipairs({ "save", "deploy" }) do
			for _, boundary in ipairs(BOUNDARIES) do
				Fixture.with_desk(function(desk)
					fail_at(desk, step)
					desk.regenerate_answers = { deploys }
					desk.calls.lease_phase = "idle"
					helpers.assert_eq(boundary.stop(desk.remap), true, boundary.name)
					helpers.assert_eq(desk.remap.settings_pending(), false, boundary.name)
					helpers.assert_eq(desk.regenerations, 1, boundary.name)
				end)
			end
		end
	end)

	helpers.it("is refused, naming the edit, while they cannot be", function()
		for _, boundary in ipairs(BOUNDARIES) do
			Fixture.with_desk(function(desk)
				fail_at(desk, "save")
				desk.save_answers = { { false } }
				desk.calls.lease_phase = "idle"
				helpers.assert_eq(boundary.stop(desk.remap), false, boundary.name)
				helpers.assert_eq(desk.logged("error", boundary.name, LABEL, "'rollback-persistence'"), 1, boundary.name)
				helpers.assert_eq(#desk.saves, 1, boundary.name .. ": one retry")
				helpers.assert_true(desk.remap.is_running())
			end)
		end
	end)

	helpers.it("is refused without a retry while an edit is being deployed", function()
		for _, boundary in ipairs(BOUNDARIES) do
			Fixture.with_desk(function(desk)
				helpers.assert_true(desk.remap.clear_all_bindings())
				desk.calls.lease_phase = "idle"
				helpers.assert_eq(boundary.stop(desk.remap), false, boundary.name)
				helpers.assert_eq(desk.regenerations, 1, boundary.name)
				helpers.assert_eq(desk.logged("error", boundary.name, "'candidate-regeneration-pending'"), 1, boundary.name)
			end)
		end
	end)
end)
