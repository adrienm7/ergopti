--- tests/unit/keyboard/engine/settings_edit/test_restore_settings.lua

--- ==============================================================================
--- MODULE: Capturing And Restoring The Remap Settings
--- DESCRIPTION:
--- A parent transaction (the global « restore recommended ») captures the remap
--- settings, then puts them back when a later part is refused. Every persisted
--- field must come back exactly, a snapshot that is not one is refused before
--- anything is written, and none is taken while another edit is under way.
--- ==============================================================================

local helpers = require("tests.helpers")
package.loaded["tests.support.keyboard.settings_edit_fixture"] = nil
local Fixture = require("tests.support.keyboard.settings_edit_fixture")
local KEY, COMBO = Fixture.KEY, Fixture.COMBO

local LABEL = "Restore captured settings"

--- Accepts a regeneration and answers its terminal at once.
local function deploys(on_done)
	on_done(true, "ready")
	return true
end

--- Settings with no value in common with the user's, flags off.
local function other_settings(changes)
	local settings = Fixture.recommended_settings()
	settings.enabled = true
	for name, value in pairs(changes or {}) do settings[name] = value end
	return settings
end





helpers.describe("restoring captured remap settings", function()
	helpers.it("puts every persisted field back, on disk and in force", function()
		Fixture.with_desk(function(desk)
			local wanted = other_settings()
			local given = Fixture.clone(wanted)
			desk.regenerate_answers = { deploys }
			local on_done, received = desk.outcomes()
			helpers.assert_true(desk.remap.restore_settings(given, on_done))
			Fixture.assert_outcome(received, { true, "ready", 0 })
			helpers.assert_eq(desk.remap.snapshot_settings(), wanted)
			helpers.assert_eq(#desk.saves, 1)
			helpers.assert_eq(desk.saves[1].settings, wanted, "the same settings are written")
			helpers.assert_eq(desk.saves[1].path, Fixture.SETTINGS)
			helpers.assert_nil(desk.saves[1].overwrite, "an unreadable file is never overwritten by a restore")
			helpers.assert_nil(desk.saves[1].expected)
			helpers.assert_nil(desk.saves[1].intent)
			helpers.assert_eq(desk.regenerations, 1)

			given.tap_hold_config[KEY].tap = "borrowed"
			given.mod_combos_config[COMBO].tap = "borrowed"
			helpers.assert_eq(desk.remap.snapshot_settings(), wanted, "the caller's table is not kept")
			desk.regenerate_answers = { deploys }
			desk.remap.restore_settings(wanted, function() error("the window closed") end)
			helpers.assert_eq(desk.logged("error", LABEL, "the window closed"), 1)
		end)
	end)

	helpers.it("keeps the switches the user never set unset, and entries it does not know", function()
		Fixture.with_desk(function(desk)
			local wanted = other_settings({ tap_holds_enabled = true })
			wanted.key_combinations_enabled, wanted.mod_combos_enabled = nil, nil
			wanted.lone_modifier_tap_max_ms = nil
			wanted.tap_hold_config.future = "kept as it is"
			wanted.mod_combos_config.future = "kept too"
			local given = Fixture.clone(wanted)
			given.tap_holds_enabled = nil
			desk.regenerate_answers = { deploys }
			helpers.assert_true(desk.remap.restore_settings(given))
			helpers.assert_eq(desk.remap.snapshot_settings(), wanted, "absent Tap-Holds are on")
			helpers.assert_eq(desk.saves[1].settings, wanted)
		end)
	end)

	helpers.it("refuses anything that is not a snapshot, before any write", function()
		Fixture.with_desk(function(desk)
			local before = desk.remap.snapshot_settings()
			local malformed = {
				tap_hold_config = "keys", mod_combos_config = 7, enabled = "yes",
				tap_hold_timeout_ms = "200", sticky_timeout_ms = "2000", lone_modifier_tap_max_ms = "500",
				simultaneous_threshold_ms = "50", combo_symmetric = "no",
				key_combinations_enabled = "on", mod_combos_enabled = 1,
			}
			local requests = { missing = { nil }, word = { "settings" } }
			for field, value in pairs(malformed) do requests[field] = { other_settings({ [field] = value }) } end
			for name, request in pairs(requests) do
				local on_done, received = desk.outcomes()
				helpers.assert_eq(desk.remap.restore_settings(request[1], on_done), false, name)
				Fixture.assert_outcome(received, { false, "invalid-settings-snapshot", 0 }, name)
			end
			helpers.assert_eq(#desk.saves, 0)
			helpers.assert_eq(desk.regenerations, 0)
			helpers.assert_eq(desk.remap.snapshot_settings(), before)
			desk.remap.restore_settings({}, function() error("the window closed") end)
			helpers.assert_eq(desk.logged("error", LABEL, "the window closed"), 1, "the failure names the operation")
		end)
	end)
end)

helpers.describe("restoring remap settings at the wrong moment", function()
	helpers.it("refuses a snapshot taken with the integration switched the other way", function()
		for _, on in ipairs({ true, false }) do
			Fixture.with_desk(function(desk)
				local on_done, received = desk.outcomes()
				helpers.assert_eq(desk.remap.restore_settings(other_settings({ enabled = not on }), on_done), false)
				Fixture.assert_outcome(received, { false, "enabled-intent-changed", 0 })
				desk.remap.restore_settings(other_settings({ enabled = not on }), function() error("the window closed") end)
				helpers.assert_eq(desk.logged("error", LABEL, "the window closed"), 1)
				helpers.assert_eq(#desk.saves, 0)
				helpers.assert_eq(desk.remap.snapshot_settings().enabled, on)
			end, { initially_enabled = on, seed = false })
		end
	end)

	helpers.it("refuses an unknown layer receipt and a bridge that never started", function()
		Fixture.with_desk(function(desk)
			local on_done, received = desk.outcomes()
			helpers.assert_eq(desk.remap.restore_settings(other_settings(), on_done, {}), false)
			Fixture.assert_outcome(received, { false, "invalid-navigation-layer-receipt", 0 })
			desk.remap.restore_settings(other_settings(), function() error("the window closed") end, {})
			helpers.assert_eq(desk.logged("error", LABEL, "the window closed"), 1)
			helpers.assert_eq(#desk.saves, 0)
		end)
		Fixture.with_desk(function(desk)
			local on_done, received = desk.outcomes()
			helpers.assert_eq(desk.remap.restore_settings(other_settings(), on_done), false)
			Fixture.assert_outcome(received, { false, "not-initialized", 0 })
			helpers.assert_eq(#desk.saves, 0)
		end, { skip_init = true, seed = false })
	end)
end)

helpers.describe("capturing the remap settings", function()
	helpers.it("gives a detached copy of the persisted fields only", function()
		Fixture.with_desk(function(desk)
			local snapshot = desk.remap.snapshot_settings()
			helpers.assert_eq(snapshot, Fixture.user_settings())
			snapshot.tap_hold_config[KEY].tap = "borrowed"
			snapshot.mod_combos_config[COMBO] = nil
			helpers.assert_eq(desk.remap.snapshot_settings(), Fixture.user_settings())
		end)
	end)

	helpers.it("takes none while an edit or a switch is under way, nor after the end", function()
		local moments = {
			["an edit waits for its deploy"] = function(remap) helpers.assert_true(remap.clear_all_bindings()) end,
			["the switch waits for its lease"] = function(remap) helpers.assert_true(remap.set_enabled(false)) end,
			["the bridge is stopping"] = function(remap) helpers.assert_true(remap.revoke("quit")) end,
		}
		for moment, reach in pairs(moments) do
			Fixture.with_desk(function(desk)
				reach(desk.remap)
				helpers.assert_nil(desk.remap.snapshot_settings(), moment)
				helpers.assert_eq(desk.logged("error", "snapshot refused"), 1, moment)
			end)
		end
	end)

	helpers.it("takes none while switching off waits for the installer to stop", function()
		local installer = { run_first_run_wizard = function() return true end, stop = function() return true end }
		Fixture.with_desk(function(desk)
			helpers.assert_true(desk.remap.set_enabled(false))
			helpers.assert_nil(desk.remap.snapshot_settings())
			helpers.assert_eq(desk.logged("error", "snapshot refused"), 1)
		end, { onboarding_module = installer })
	end)

	helpers.it("takes none before the bridge started, nor while it starts", function()
		Fixture.with_desk(function(desk)
			helpers.assert_nil(desk.remap.snapshot_settings())
			helpers.assert_eq(desk.logged("error", "snapshot_settings"), 1, "the early call is named")
			local variables = require("keyboard.adapters.karabiner.ke_variables")
			local register, during = variables.set_recovery_observer, "never asked"
			variables.set_recovery_observer = function(...)
				during = desk.remap.snapshot_settings()
				return register(...)
			end
			helpers.assert_true(desk.remap.init({ expand_path = function(path) return path end }))
			variables.set_recovery_observer = register
			helpers.assert_nil(during, "the lifecycle is not running yet")
			helpers.assert_eq(desk.logged("error", "snapshot refused"), 1)
			helpers.assert_type(desk.remap.snapshot_settings(), "table")
		end, { skip_init = true, seed = false })
	end)
end)
