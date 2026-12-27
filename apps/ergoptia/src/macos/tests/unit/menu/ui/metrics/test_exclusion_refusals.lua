--- tests/unit/menu/ui/metrics/test_exclusion_refusals.lua

--- ==============================================================================
--- MODULE: Excluded Applications, Refused Changes
--- DESCRIPTION:
--- An application stays excluded from Metrics when the engine, the settings or
--- the menu fails in the middle of a change, and the next change still works.
--- ==============================================================================

local helpers = require("tests.helpers")
local Menu = require("tests.support.metrics.opened_metrics_menu")

--- Runs the picker of a user who already excludes one application, with an
--- engine that remembers the list it filters with.
local function excluding(ctx, body)
	Menu.opened({ state = { keystats_disabled_apps = { "bank" } }, ctx = ctx }, function(world, errors)
		world.filtered = world.state.keystats_disabled_apps
		world.engine.set_disabled_apps = function(list) world.filtered = list end
		body(world, errors)
	end)
end

local function assert_kept(world, label)
	helpers.assert_eq(world.state.keystats_disabled_apps, { "bank" }, label .. ": shown")
	helpers.assert_eq(world.filtered, { "bank" }, label .. ": filtered")
end

helpers.describe("Excluded applications: a change that fails", function()
	helpers.it("keeps the exclusion when this engine cannot take a list", function()
		excluding(nil, function(world, errors)
			world.engine.set_disabled_apps = nil
			helpers.assert_eq(world.picker.change({}), false)
			assert_kept(world, "no setter")
			helpers.assert_eq(world.saves, 0)
			helpers.assert_eq(errors, { "Excluded-app runtime setter is unavailable." })
		end)
	end)

	helpers.it("gives the engine the old list back when it raises or the save fails", function()
		local failure
		local function save()
			if failure == "raises" then error("disk full") end
			return failure ~= "refuses" and true or nil
		end
		for _, name in ipairs({ "engine", "raises", "refuses" }) do
			failure = name
			excluding({ save_prefs = save }, function(world, errors)
				local set = world.engine.set_disabled_apps
				world.engine.set_disabled_apps = function(list)
					set(list)
					if name == "engine" and #list == 0 then error("modifiers pending") end
				end
				helpers.assert_eq(world.picker.change({}), false, name)
				assert_kept(world, name)
				helpers.assert_eq(#errors, 1, name)
				helpers.assert_contains(errors[1], "rollback called=true", name)
			end)
		end
	end)

	helpers.it("answers false when the engine cannot be reached, and takes the next change", function()
		excluding(nil, function(world, errors)
			local engine, preload = package.loaded["metrics.engine"], package.preload["metrics.engine"]
			package.loaded["metrics.engine"] = nil
			package.preload["metrics.engine"] = function() error("cannot load") end
			local ok, answer = pcall(world.picker.change, {})
			package.loaded["metrics.engine"], package.preload["metrics.engine"] = engine, preload
			helpers.assert_eq({ ok, answer }, { true, false })
			assert_kept(world, "unreachable")
			helpers.assert_eq(errors, { "Excluded-app update raised; changes were not acknowledged." })
			helpers.assert_eq(world.picker.change({ "bank", "mail" }), true)
			helpers.assert_eq(world.filtered, { "bank", "mail" })
		end)
	end)

	helpers.it("keeps a saved change when only the repaint fails", function()
		excluding({ updateMenu = function() error("menu gone") end }, function(world, errors)
			helpers.assert_eq(world.picker.change({ "bank", "mail" }), true)
			helpers.assert_eq(world.state.keystats_disabled_apps, { "bank", "mail" })
			helpers.assert_eq(world.filtered, { "bank", "mail" })
			helpers.assert_eq(errors, {})
		end)
	end)
end)
