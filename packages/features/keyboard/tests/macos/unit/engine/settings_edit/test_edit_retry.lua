--- tests/unit/keyboard/engine/settings_edit/test_edit_retry.lua

--- ==============================================================================
--- MODULE: Retrying A Remap Edit From Inside Its Own Recovery
--- DESCRIPTION:
--- Taking back the navigation layer runs code that can come back into the
--- remap: the recovery is then finished by that inner call, and a new edit may
--- already own the settings when the outer one goes on. The outer one stops
--- there. A layer still owed is also retried before the bridge stops.
--- ==============================================================================

local helpers = require("tests.helpers")
package.loaded["tests.support.keyboard.settings_edit_fixture"] = nil
local Fixture = require("tests.support.keyboard.settings_edit_fixture")

local SCOPE_LAYER = "keyboard.engine.layers.scope_layer"

local function loses_worker(on_done)
	on_done(false, "worker-lost")
	return true
end

local function deploys(on_done)
	on_done(true, "ready")
	return true
end

--- Runs a body over a desk whose restored layer is taken back by `take_back`.
local function with_layer(take_back, body)
	helpers.with_stub_scope({ SCOPE_LAYER }, function()
		Fixture.with_desk(function(desk)
			package.loaded[SCOPE_LAYER] = { import = function()
				return { prepare = function() return true end, restore = function() return take_back(desk) end,
					settled = function() end, receipt = function() return nil end }
			end }
			body(desk)
		end)
	end)
end

--- Restores the Tap-Holds.
--- @return any accepted, table received
local function restore_keys(desk)
	local on_done, received = desk.outcomes()
	return desk.remap.apply_scope({ scope = "tap_holds", mode = "recommended",
		backup_path = "/remap/tap_hold.backup" }, on_done), received
end





helpers.describe("the recovery of a remap edit entered twice", function()
	helpers.it("leaves the edit that started meanwhile", function()
		local failures = {
			deployed = loses_worker,
			never_deployed = function(on_done) on_done(false, "script-paused"); return false end,
		}
		for name, failure in pairs(failures) do
			local entered, second = false, nil
			with_layer(function(desk)
				if entered then return true end
				entered = true
				helpers.assert_eq(desk.remap.retry_settings_recovery(), true, name)
				local on_done
				on_done, second = desk.outcomes()
				helpers.assert_eq(desk.remap.clear_all_bindings(on_done), true, name)
				return true
			end, function(desk)
				desk.regenerate_answers = name == "deployed" and { failure, deploys } or { failure }
				local _, received = restore_keys(desk)
				helpers.assert_eq(#received, 1, name)
				helpers.assert_eq(#second, 0, name)
				helpers.assert_eq(desk.remap.settings_pending(), true, name .. ": the new edit is still deployed")
				local own = name == "deployed" and 3 or 2
				helpers.assert_eq(desk.regenerations, own, name)
				desk.terminals[own](true, "ready")
				helpers.assert_eq(second[1][1], true, name)
				helpers.assert_eq(desk.remap.get_tap_action(Fixture.KEY), "none", name)
			end)
		end
	end)
end)

helpers.describe("a remap edit whose recovery waits", function()
	helpers.it("names its step to the edits it refuses", function()
		Fixture.with_desk(function(desk)
			desk.regenerate_answers = { loses_worker }
			helpers.assert_true(desk.remap.clear_all_bindings())
			helpers.assert_eq(desk.remap.set_tap_hold_timeout(333), false)
			helpers.assert_eq(desk.logged("error", "'rollback-regeneration-pending'"), 1)
			helpers.assert_eq(desk.regenerations, 2)
		end)
		Fixture.with_desk(function(desk)
			desk.save_answers = { { true }, { false } }
			desk.regenerate_answers = { loses_worker }
			helpers.assert_true(desk.remap.clear_all_bindings())
			helpers.assert_eq(desk.logged("error", "Clear-all bindings inverse did not persist"), 1)
			helpers.assert_eq(desk.logged("error", "Clear-all bindings inverse persistence remains pending"), 1)
		end)
	end)

	helpers.it("names its step to an edit started from the save itself", function()
		Fixture.with_desk(function(desk)
			desk.save_answers = { function()
				helpers.assert_eq(desk.remap.set_tap_hold_timeout(333), false)
				return { true }
			end }
			helpers.assert_true(desk.remap.clear_all_bindings())
			helpers.assert_eq(desk.logged("error", "'candidate-persistence'"), 1)
		end)
	end)

	helpers.it("is retried for its layer before the next edit and before the bridge stops", function()
		local boundaries = {
			setting = function(remap) return remap.set_tap_hold_timeout(333) end,
			edit = function(remap) return remap.clear_all_bindings() end,
			revoke = function(remap) return remap.revoke("quit") end,
			teardown = function(remap) return remap.teardown_local() end,
		}
		for name, cross in pairs(boundaries) do
			local free = false
			with_layer(function() return free, "in use" end, function(desk)
				desk.regenerate_answers = { loses_worker }
				restore_keys(desk)
				desk.calls.lease_phase = "idle"
				helpers.assert_eq(cross(desk.remap), false, name)
				helpers.assert_eq(desk.logged("error", "'rollback-sibling'"), 1, name)
				free = true
				desk.regenerate_answers = { deploys, deploys }
				helpers.assert_eq(cross(desk.remap), true, name)
				helpers.assert_eq(desk.remap.settings_pending(), false, name)
			end)
		end
	end)
end)
