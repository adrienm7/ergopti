--- tests/unit/keyboard/tap_hold/manager/test_manager_retired_configurations.lua

--- ==============================================================================
--- MODULE: What A Settings Change Leaves In Memory (Linux)
--- DESCRIPTION:
--- Every change of a tap-hold setting builds an engine, a pair source and a
--- loaded configuration. The ones it replaced are given back to the system, or
--- a daemon that runs for weeks grows with each change.
--- ==============================================================================

local helpers = require("tests.helpers")
local Fixture = require("tests.support.core.input_owner_fixture")

local RELOADS = 5
local CHORD = "[mod_combos]\nsimultaneous_threshold_ms = 87\nsymmetric = true\n[mod_combos.config.tab_then_caps_lock]\ncombo = \"copy\"\n"
local PAIRS = '[shortcuts.key_combination_taps]\ncaps_lock_then_tab = "copy"\n'

--- Collects everything free: a weak key goes first, what it alone kept next, and
--- what that led to last.
local function collect()
	for _ = 1, 3 do collectgarbage() end
end

local function cases()
	helpers.it("(tap-hold-reload-memory) gives back what a reload replaced, with and without key pairs", function()
		for _, config in ipairs({ PAIRS, "[mod_combos]\nenabled = false\n" }) do
			Fixture.with_manager_session({ public_chords = true, before_manager = function(s) s.bytes = config end }, function(s)
				local seen = setmetatable({}, { __mode = "k" })
				local function note()
					for part, value in pairs(s.manager.configuration_snapshot()) do seen[value] = part end
				end
				for _ = 1, RELOADS do
					note()
					assert(s.manager.reload())
				end
				s.engine, s.owner = nil, nil
				collect()
				local kept = {}
				for _, part in pairs(seen) do kept[part] = (kept[part] or 0) + 1 end
				helpers.assert_eq(kept, {}, config)
			end)
		end
	end)

	helpers.it("(tap-hold-reload-memory) still runs what is in use once the rest is gone", function()
		Fixture.with_manager_session({ public_chords = true, before_manager = function(s) s.bytes = CHORD end }, function(s)
			for _ = 1, RELOADS do assert(s.manager.reload()) end
			collect()
			helpers.assert_eq({ s.manager.is_active(), s.manager.published_binding_catalogue() ~= nil }, { true, true })
			s.rows = {}
			s.edge("a", 58, 1, 1000)
			helpers.assert_eq(s.rows, {}, "the first key waits for the second")
			collect()
			s.edge("a", 15, 1, 1010)
			s.edge("a", 15, 0, 1011)
			s.edge("a", 58, 0, 1012)
			helpers.assert_eq({ s.actions, s.rows }, { { { "copy", "combination__tab_then_caps_lock" } }, {} })
		end)
	end)

	helpers.it("(tap-hold-reload-memory) still restores a configuration someone kept", function()
		Fixture.with_manager_session({ public_chords = true, before_manager = function(s) s.bytes = PAIRS end }, function(s)
			local snapshot = s.manager.configuration_snapshot()
			for _ = 1, RELOADS do assert(s.manager.reload()) end
			collect()
			helpers.assert_eq(s.manager.restore_configuration(snapshot), true)
			helpers.assert_eq({ s.manager.is_active(), s.manager.managed_combination_catalogue_current(snapshot.combinations) },
				{ true, true })
			assert(s.manager.set_paused(true))
			assert(s.manager.set_paused(false))
			helpers.assert_eq(s.manager.is_active(), true)
		end)
	end)
end

helpers.describe("tap-hold manager: retired configurations (manager-retired-configurations)", cases)
