--- tests/unit/keyboard/engine/settings_edit/test_scope_backup.lua

--- ==============================================================================
--- MODULE: The Backup Before A Remap Scope Is Replaced
--- DESCRIPTION:
--- « Restore recommended » and « clear » replace a whole part of the user's
--- keyboard settings, held by tap_hold.toml and the config.toml beside it. Both
--- files are backed up and read back first; when either backup cannot be
--- proven, nothing is replaced and the log says why.
--- ==============================================================================

local helpers = require("tests.helpers")
package.loaded["tests.support.keyboard.settings_edit_fixture"] = nil
local Fixture = require("tests.support.keyboard.settings_edit_fixture")
local SETTINGS, ROWS, SOURCE = Fixture.SETTINGS, Fixture.ROWS, Fixture.SOURCE

local BACKUP = "/remap/tap_hold.backup"
local ROWS_BACKUP = BACKUP .. ".config"
local ROWS_SOURCE = "[tap_holds]\nenabled = true\n"

--- Clears the Tap-Hold keys over the backup.
--- @return any accepted, table received
local function clear_keys(desk)
	local on_done, received = desk.outcomes()
	return desk.remap.apply_scope({ scope = "tap_holds", mode = "clear", backup_path = BACKUP }, on_done), received
end

--- Asserts the refused scope changed nothing.
local function assert_untouched(desk, received, name)
	Fixture.assert_outcome(received, { false, "backup-refused", 2 }, name)
	helpers.assert_eq(#desk.saves, 0, name)
	helpers.assert_eq(desk.regenerations, 0, name)
	helpers.assert_eq(desk.files[SETTINGS], SOURCE, name)
	helpers.assert_eq(desk.remap.get_tap_action(Fixture.KEY), "escape", name)
end





helpers.describe("the backup taken before a remap scope is replaced", function()
	helpers.it("holds the exact bytes of both files, which the save must still find", function()
		local cases = {
			{ settings = SOURCE, rows = ROWS_SOURCE },
			{ settings = SOURCE },
			{ rows = ROWS_SOURCE },
			{},
		}
		for index, case in ipairs(cases) do
			Fixture.with_desk(function(desk)
				desk.files = { [SETTINGS] = case.settings, [ROWS] = case.rows }
				local at_save
				desk.save_answers = { function()
					at_save = { settings = desk.files[BACKUP], rows = desk.files[ROWS_BACKUP] }
					return { true }
				end }
				helpers.assert_eq(clear_keys(desk), true, tostring(index))
				helpers.assert_eq(at_save, case, "both backups exist before the save")
				local source = { status = case.settings and "ok" or "absent", content = case.settings,
					config = { status = case.rows and "ok" or "absent", content = case.rows } }
				helpers.assert_eq(desk.saves[1].expected, source, tostring(index))
				helpers.assert_nil(desk.saves[1].overwrite)
			end)
		end
	end)

	helpers.it("refuses the scope when a file cannot be read", function()
		local cases = {
			{ path = SETTINGS, content = nil, status = "error", detail = "remap source is unreadable" },
			{ path = SETTINGS, content = nil, status = "ok", detail = "remap source is unreadable" },
			{ path = SETTINGS, content = SOURCE, status = "error", detail = "remap source is unreadable" },
			{ path = ROWS, content = ROWS_SOURCE, status = "error", detail = "config.toml is unreadable" },
		}
		for _, case in ipairs(cases) do
			Fixture.with_desk(function(desk)
				desk.reads[case.path] = function() return case.content, case.status end
				local accepted, received = clear_keys(desk)
				helpers.assert_eq(accepted, false)
				assert_untouched(desk, received, case.detail)
				helpers.assert_eq(desk.logged("error", "Remap scope refused before any settings write", case.detail), 1)
				helpers.assert_eq(desk.remap.settings_pending(), false)
				helpers.assert_nil(desk.files[BACKUP])
			end)
		end
	end)

	helpers.it("refuses the scope when either backup is refused or cannot be read back", function()
		local ports = {
			["backup refused: no room"] = function(desk, path)
				desk.writes[path] = function() return false, "no room" end
			end,
			["backup refused: no space"] = function(desk, path)
				desk.writes[path] = function() return false, "no space", "not a cleanup" end
			end,
			["backup verification failed"] = function(desk, path)
				desk.writes[path] = function() desk.files[path] = "truncated"; return true end
			end,
		}
		for detail, refuse in pairs(ports) do
			for _, path in ipairs({ BACKUP, ROWS_BACKUP }) do
				Fixture.with_desk(function(desk)
					desk.files[ROWS] = ROWS_SOURCE
					refuse(desk, path)
					local accepted, received = clear_keys(desk)
					helpers.assert_eq(accepted, false)
					assert_untouched(desk, received, detail .. " " .. path)
					helpers.assert_eq(desk.logged("error", "Remap scope refused before any settings write", detail), 1)
					helpers.assert_eq(desk.remap.settings_pending(), false)
				end)
			end
		end
	end)

	helpers.it("refuses a backup whose reading back fails, whatever it returned", function()
		Fixture.with_desk(function(desk)
			local reads = 0
			desk.writes[BACKUP] = function() return true end
			desk.reads[BACKUP] = function()
				reads = reads + 1
				return SOURCE, reads == 1 and "absent" or "error"
			end
			local _, received = clear_keys(desk)
			assert_untouched(desk, received)
		end)
	end)

	helpers.it("owes the cleanup of a refused backup before any other edit", function()
		for _, path in ipairs({ BACKUP, ROWS_BACKUP }) do
			Fixture.with_desk(function(desk)
				desk.files[ROWS] = ROWS_SOURCE
				local free = false
				desk.writes[path] = function()
					return false, "still locked", function()
						if free then return true, nil, false end
						return false, "still locked"
					end
				end
				local accepted, received = clear_keys(desk)
				helpers.assert_eq(accepted, false, path)
				assert_untouched(desk, received, path)
				helpers.assert_eq(desk.remap.settings_pending(), true, path)
				helpers.assert_eq(desk.remap.retry_settings_recovery(), false, path)
				local on_done, second = desk.outcomes()
				helpers.assert_eq(desk.remap.clear_all_bindings(on_done), false)
				Fixture.assert_outcome(second, { false, "bulk-settings-busy", 0 }, path)
				helpers.assert_eq(desk.logged("error", "'rollback-sibling'"), 1, path)
				free = true
				helpers.assert_eq(desk.remap.retry_settings_recovery(), true, path)
				helpers.assert_eq(desk.remap.settings_pending(), false, path)
				assert_untouched(desk, received, path)
			end)
		end
	end)

	helpers.it("owes nothing when the refused backup's cleanup answers at once", function()
		Fixture.with_desk(function(desk)
			desk.writes[BACKUP] = function() return false, "raced", function() return true, nil, false end end
			local accepted, received = clear_keys(desk)
			helpers.assert_eq(accepted, false)
			assert_untouched(desk, received)
			helpers.assert_eq(desk.remap.settings_pending(), false)
		end)
	end)
end)
