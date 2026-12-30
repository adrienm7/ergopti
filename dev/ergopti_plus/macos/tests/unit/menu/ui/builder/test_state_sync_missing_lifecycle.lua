--- tests/unit/menu/ui/builder/test_state_sync_missing_lifecycle.lua

--- ==============================================================================
--- MODULE: Menu State Sync Missing Lifecycle
--- DESCRIPTION:
--- An owner that lacks the method a saved value asks for is refused: the sync
--- never runs the opposite method, and no start is left pending for good.
--- ==============================================================================

local helpers = require("tests.helpers")

local Fixture = require("tests.support.menu.state_sync_transcript_mut")
local World = require("tests.support.menu.state_sync_world_mut")
local with_shortcuts = require("tests.support.menu.state_sync_engines_world_mut").with_shortcuts

helpers.describe("menu state sync with a missing lifecycle method", function()
	helpers.it("never switches a shortcut the opposite way", function()
		for _, case in ipairs({ { saved = true, present = "disable", wanted = "shortcuts.enable" },
			{ saved = false, present = "enable", wanted = "shortcuts.disable" } }) do
			Fixture.with_state(function(f)
				with_shortcuts(f, { case.present, "is_enabled" })
				f.saved.shortcut_keys = { copy = case.saved }
				f.answers["shortcuts.is_enabled"] = not case.saved
				local committed, report = f.sync()
				helpers.assert_eq(committed, false)
				helpers.assert_eq(report.failures,
					{ World.failure("shortcuts", case.wanted .. " copy", "unavailable") })
				helpers.assert_eq(f.lines()[2], "shortcuts.is_enabled copy")
			end)
		end
	end)

	helpers.it("settles a deferred Metrics start the engine cannot run", function()
		Fixture.with_state(function(f)
			local demoted = {}
			f.deps.core_mods.keystats = f.owner("keystats", {}, { is_running = function() return false end })
			f.deps.on_runtime_demotion = function(record) demoted[#demoted + 1] = record end
			f.state.keystats_enabled = true
			f.sync()
			helpers.assert_eq(f.module.metrics_start_pending(), true)
			f.deferred()
			helpers.assert_eq(f.module.metrics_start_pending(), false)
			helpers.assert_eq(f.state.keystats_enabled, false)
			helpers.assert_eq(#demoted, 1)
		end)
	end)
end)
