--- tests/unit/keyboard/engine/settings_edit/test_tap_hold_file_refused.lua

--- ==============================================================================
--- MODULE: Tap-Hold File Held By Another Program
--- DESCRIPTION:
--- config.toml is written before tap_hold.toml. When another program holds the
--- second file, the edit is refused: the first file goes back, and the user can
--- change their keyboard settings again as soon as the file is free, without
--- having to relaunch the app.
--- ==============================================================================

local helpers = require("tests.helpers")
local Edit = require("tests.support.keyboard.settings_edit_fixture")
local with_settings_files = require("tests.support.keyboard.real_settings_files")

local KEYS = '# my keys\n[tap_holds.caps_lock]\ntap = "escape"\n'
local ROWS = "# my delays\n[tap_holds]\nsticky_timeout_ms = 1111\n"

--- Runs a body over a tap_hold.toml that refuses to be written.
--- @param body function Receives the desk.
local function with_locked_file(body)
	with_settings_files(KEYS, ROWS, function(desk)
		desk.locked_writes = 0
		desk.writes[Edit.SETTINGS] = function()
			desk.locked_writes = desk.locked_writes + 1
			return false, "locked"
		end
		body(desk)
	end)
end

helpers.describe("keyboard settings whose tap_hold.toml is held by another program", function()
	helpers.it("refuses the edit, puts config.toml back and owes nothing", function()
		with_locked_file(function(desk)
			local on_done, received = desk.outcomes()
			helpers.assert_eq(desk.remap.reset_to_defaults(on_done), false)
			Edit.assert_outcome(received, { false, "candidate-persistence-failed", received[1][3] })
			helpers.assert_eq(desk.locked_writes, 1, "a file never written has nothing to restore")
			helpers.assert_eq(desk.files[Edit.ROWS], ROWS)
			helpers.assert_eq(desk.files[Edit.SETTINGS], KEYS)
			helpers.assert_eq(desk.regenerations, 0, "the rules in force never changed")
			helpers.assert_eq(desk.remap.settings_pending(), false)
		end)
	end)

	helpers.it("accepts the next setting once the file is free", function()
		with_locked_file(function(desk)
			desk.remap.reset_to_defaults(function() end)
			desk.writes[Edit.SETTINGS] = nil
			helpers.assert_true(desk.remap.set_tap_hold_timeout(345))
			helpers.assert_eq(desk.remap.get_tap_hold_timeout(), 345)
			helpers.assert_contains(desk.files[Edit.SETTINGS], "345")
		end)
	end)

	helpers.it("undoes a single setting written to config.toml alone", function()
		with_locked_file(function(desk)
			helpers.assert_eq(desk.remap.set_sticky_timeout(1500), false)
			helpers.assert_eq(desk.files[Edit.ROWS], ROWS)
			helpers.assert_eq(desk.remap.get_sticky_timeout(), 1111)
			helpers.assert_eq(desk.remap.settings_pending(), false)
		end)
	end)
end)
