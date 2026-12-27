--- tests/unit/keyboard/engine/settings_edit/test_clear_and_reset.lua

--- ==============================================================================
--- MODULE: Clearing And Resetting The Remap Bindings
--- DESCRIPTION:
--- The menus tell the user how many bindings a clear removed, and a clear or a
--- reset started from the Tap-Hold submenu leaves the key combinations alone.
--- ==============================================================================

local helpers = require("tests.helpers")
package.loaded["tests.support.keyboard.settings_edit_fixture"] = nil
local Fixture = require("tests.support.keyboard.settings_edit_fixture")
local KEY, OTHER, COMBO = Fixture.KEY, Fixture.OTHER_KEY, Fixture.COMBO

local UNBOUND = { tap = "none", hold = "none", combo = "none" }
-- Every way a combination can be stored, and how many bindings it holds.
local COMBINATIONS = {
	{ nil, 0 }, { {}, 0 }, { UNBOUND, 0 }, { { tap = "copy" }, 1 }, { { hold = "cmd" }, 1 }, { { combo = "copy" }, 1 },
	{ { tap = "copy", hold = "cmd", combo = "paste" }, 1 },
}

--- Runs one command whose deploy succeeds and returns the count it reports.
local function counted(desk, command, name)
	desk.regenerate_answers = { function(on_done) on_done(true, "ready"); return true end }
	local on_done, received = desk.outcomes()
	helpers.assert_eq(command(on_done), true, name)
	helpers.assert_eq({ received[1][1], received[1][2] }, { true, "ready" }, name)
	return received[1][3]
end

--- The user's settings with some fields replaced.
local function user(changes)
	return Fixture.user_settings(changes)
end





helpers.describe("clearing remap bindings", function()
	helpers.it("clears one key, keeps its delay and counts it only when it did something", function()
		Fixture.with_desk(function(desk)
			local remap = desk.remap
			local function clear(key)
				return counted(desk, function(on_done) return remap.clear_tap_hold_binding(key, on_done) end, key)
			end
			helpers.assert_eq(clear(OTHER), 1)
			local expected = user()
			expected.tap_hold_config[OTHER] = { tap = "none", hold = "none", timeout_ms = 321 }
			helpers.assert_eq(remap.snapshot_settings(), expected)
			helpers.assert_eq(clear(OTHER), 0, "already clear")
			helpers.assert_eq(clear("escape"), 0, "never bound")
			expected.tap_hold_config.escape = { tap = "none", hold = "none" }
			helpers.assert_eq(remap.snapshot_settings(), expected)
		end)
	end)

	helpers.it("clears one combination and counts it only when it did something", function()
		Fixture.with_desk(function(desk)
			for index, case in ipairs(COMBINATIONS) do
				desk.seed({ mod_combos_config = { [COMBO] = case[1], other = { tap = "copy" } } })
				helpers.assert_eq(counted(desk, function(on_done)
					return desk.remap.clear_combo_binding(COMBO, on_done)
				end), case[2], tostring(index))
				helpers.assert_eq(desk.remap.snapshot_settings(),
					user({ mod_combos_config = { [COMBO] = UNBOUND, other = { tap = "copy" } } }), tostring(index))
			end
		end)
	end)

	helpers.it("clears every key, and every combination when asked to", function()
		Fixture.with_desk(function(desk)
			local keys = { [KEY] = { tap = "none", hold = "none" }, [OTHER] = { tap = "none", hold = "none", timeout_ms = 321 } }
			for index, case in ipairs(COMBINATIONS) do
				desk.seed({ mod_combos_config = { [COMBO] = case[1] } })
				helpers.assert_eq(counted(desk, desk.remap.clear_all_bindings), 2 + case[2], tostring(index))
				helpers.assert_eq(desk.remap.snapshot_settings(),
					user({ tap_hold_config = keys, mod_combos_config = { [COMBO] = UNBOUND } }), tostring(index))
				helpers.assert_eq(counted(desk, desk.remap.clear_all_bindings), 0, "nothing is left to clear")
			end
			desk.seed()
			helpers.assert_eq(counted(desk, desk.remap.clear_tap_hold_bindings), 2)
			helpers.assert_eq(desk.remap.snapshot_settings(), user({ tap_hold_config = keys }))
			helpers.assert_eq(#desk.saves, 1)
			helpers.assert_nil(desk.saves[1].overwrite, "a clear never overwrites an unreadable file")
		end)
	end)
end)

helpers.describe("resetting the remap settings", function()
	helpers.it("restores every setting, or only those of the Tap-Hold submenu", function()
		Fixture.with_desk(function(desk)
			local recommended = Fixture.recommended_settings()
			recommended.enabled = true
			helpers.assert_eq(counted(desk, desk.remap.reset_to_defaults), 3)
			helpers.assert_eq(desk.remap.snapshot_settings(), recommended)
			helpers.assert_eq(desk.saves[1].overwrite, true, "the reset repairs an unreadable file")
			helpers.assert_nil(desk.saves[1].expected)

			desk.seed()
			local scoped = user()
			for _, field in ipairs({ "tap_holds_enabled", "tap_hold_config", "tap_hold_timeout_ms",
				"lone_modifier_tap_max_ms", "sticky_timeout_ms" }) do scoped[field] = recommended[field] end
			helpers.assert_eq(counted(desk, desk.remap.reset_tap_holds_to_defaults), 2)
			helpers.assert_eq(desk.remap.snapshot_settings(), scoped)
			helpers.assert_eq(desk.saves[1].overwrite, true)
		end)
	end)

	helpers.it("refuses a scope it does not know, as a clear does", function()
		Fixture.with_desk(function(desk)
			for label, command in pairs({ ["Clear-all bindings"] = desk.remap.clear_all_bindings,
				["Reset-to-defaults"] = desk.remap.reset_to_defaults }) do
				local on_done, received = desk.outcomes()
				helpers.assert_eq(command(on_done, "shortcuts"), false, label)
				Fixture.assert_outcome(received, { false, "invalid-scope", 0 }, label)
				helpers.assert_eq(desk.logged("error", label, "'shortcuts'"), 1)
				command(function() error("the window closed") end, "shortcuts")
				helpers.assert_eq(desk.logged("error", label, "the window closed"), 1)
			end
			helpers.assert_eq(#desk.saves, 0)
			helpers.assert_eq(desk.remap.snapshot_settings(), user())
		end)
	end)
end)

helpers.describe("retrying what the remap still owes", function()
	helpers.it("settles the switch's own file first", function()
		Fixture.with_desk(function(desk, fixture)
			helpers.assert_type(fixture, "table")
			desk.remap.regenerate = desk.real_regenerate
			local free = false
			desk.save_answers = { Fixture.published(desk, false, function()
				if free then return true, nil, true end
				return false, "still locked"
			end) }
			local on_done, received = desk.outcomes()
			helpers.assert_true(desk.remap.set_enabled(true, on_done))
			helpers.assert_eq(desk.remap.retry_settings_recovery(), true, "a switch under way owes no file yet")
			desk.calls.deliver_ready()
			desk.calls.finish_stop(true)
			helpers.assert_eq(desk.remap.has_pending_settings_save(), true)
			helpers.assert_eq(desk.remap.retry_settings_recovery(), false)
			helpers.assert_eq(#received, 0)
			free = true
			helpers.assert_eq(desk.remap.retry_settings_recovery(), true)
			helpers.assert_eq(received[1][1], false)
			helpers.assert_eq(desk.files[Fixture.SETTINGS], Fixture.SOURCE)
			helpers.assert_eq(desk.remap.has_pending_settings_save(), false)
		end, { initially_enabled = false, seed = false })
	end)
end)
