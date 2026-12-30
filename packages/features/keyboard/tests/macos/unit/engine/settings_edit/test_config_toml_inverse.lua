--- tests/unit/keyboard/engine/settings_edit/test_config_toml_inverse.lua

--- ==============================================================================
--- MODULE: Refused Edit And The Two Settings Files
--- DESCRIPTION:
--- An edit of the keyboard settings writes config.toml, then tap_hold.toml. When
--- its rules cannot be deployed, or when the second file refuses, the user is
--- told that the earlier settings are back: both files must say so too, and the
--- keyboard settings must stay usable. The real Config writes files in memory.
--- ==============================================================================

local helpers = require("tests.helpers")
local Edit = require("tests.support.keyboard.settings_edit_fixture")
local with_settings_files = require("tests.support.keyboard.real_settings_files")

local KEYS = '# my keys\n[tap_holds.caps_lock]\ntap = "escape"\n'
local ROWS = "# my delays\n[tap_holds]\nsticky_timeout_ms = 1111\n\n[mod_combos]\nsimultaneous_threshold_ms = 77\n"

local function accept(on_done) on_done(true, "ready"); return true end
local function worker_lost(on_done) on_done(false, "worker-lost"); return true end

--- Runs a body whose edits go through the real Config, over two files in memory.
--- @param rows string|nil The config.toml the user has, nil for none.
--- @param body function Receives the desk.
local function with_files(rows, body)
	with_settings_files(KEYS, rows, body)
end

--- Resets every keyboard setting and answers its deployment.
local function reset(desk, answer)
	local on_done, received = desk.outcomes()
	desk.regenerate_answers = { answer, accept }
	desk.remap.reset_to_defaults(on_done)
	return received
end

helpers.describe("keyboard settings whose rules could not be deployed", function()
	helpers.it("puts both files back as they were", function()
		with_files(ROWS, function(desk)
			local written
			local received = reset(desk, function(on_done)
				written = desk.files[Edit.ROWS]
				return worker_lost(on_done)
			end)
			helpers.assert_true(written ~= ROWS, "the reset did write config.toml first")
			helpers.assert_true(received[1][1] == false, "the user is told that the reset failed")
			helpers.assert_eq(desk.files[Edit.SETTINGS], KEYS)
			helpers.assert_eq(desk.files[Edit.ROWS], ROWS, "the next launch must read the user's own delays")
			helpers.assert_eq(desk.remap.settings_pending(), false)
		end)
	end)

	helpers.it("removes the config.toml the edit had created", function()
		with_files(nil, function(desk)
			local created
			reset(desk, function(on_done)
				created = desk.files[Edit.ROWS] ~= nil
				return worker_lost(on_done)
			end)
			helpers.assert_true(created, "the reset did create config.toml")
			helpers.assert_nil(desk.files[Edit.ROWS])
			helpers.assert_eq(desk.remap.settings_pending(), false)
		end)
	end)

	helpers.it("keeps another setting saved while the rules were being deployed", function()
		with_files(ROWS, function(desk)
			reset(desk, function(on_done)
				desk.files[Edit.ROWS] = desk.files[Edit.ROWS] .. "\n[gestures]\nenabled = false\n"
				return worker_lost(on_done)
			end)
			local rows = require("core.text.engine.toml_codec").decode(desk.files[Edit.ROWS])
			helpers.assert_eq(rows.gestures, { enabled = false }, "the other setting stays")
			helpers.assert_eq(rows.tap_holds, { sticky_timeout_ms = 1111 })
			helpers.assert_eq(rows.mod_combos, { simultaneous_threshold_ms = 77 })
			helpers.assert_eq(desk.files[Edit.SETTINGS], KEYS)
			helpers.assert_eq(desk.remap.settings_pending(), false, "the keyboard settings are usable again")
		end)
	end)
end)

helpers.describe("config.toml changed or unreadable when the edit fails", function()
	helpers.it("leaves a config.toml removed meanwhile alone", function()
		with_files(ROWS, function(desk)
			reset(desk, function(on_done)
				desk.files[Edit.ROWS] = nil
				return worker_lost(on_done)
			end)
			helpers.assert_nil(desk.files[Edit.ROWS])
			helpers.assert_eq(desk.files[Edit.SETTINGS], KEYS)
			helpers.assert_eq(desk.remap.settings_pending(), false)
		end)
	end)

	helpers.it("retries while config.toml cannot be read, then restores it", function()
		with_files(ROWS, function(desk)
			reset(desk, function(on_done)
				desk.reads[Edit.ROWS] = function() return nil, "error", "busy" end
				return worker_lost(on_done)
			end)
			helpers.assert_true(desk.remap.settings_pending(), "nothing is claimed back before it is")
			desk.reads[Edit.ROWS] = nil
			desk.regenerate_answers = { accept }
			helpers.assert_true(desk.remap.retry_settings_recovery())
			helpers.assert_eq(desk.files[Edit.ROWS], ROWS)
			helpers.assert_eq(desk.files[Edit.SETTINGS], KEYS)
		end)
	end)

	helpers.it("lets the preferences save again over the restored file", function()
		local names = { "settings.engine.preferences.preferences" }
		helpers.with_stub_scope(names, function()
			local known = { status = "ok", content = ROWS }
			package.loaded[names[1]] = {
				source_snapshot = function() return known end,
				replace_source = function(path, previous, content)
					helpers.assert_eq(path, Edit.ROWS)
					if previous.status ~= known.status or previous.content ~= known.content then return false end
					known = content
					return true
				end,
			}
			with_files(ROWS, function(desk)
				reset(desk, worker_lost)
				helpers.assert_eq(known, { status = "ok", content = ROWS },
					"the preferences compare their next save with the bytes on the disk")
			end)
		end)
	end)

	helpers.it("restores both files when the preferences refuse the restored one, and says so", function()
		local names = { "settings.engine.preferences.preferences" }
		helpers.with_stub_scope(names, function()
			local refused = 0
			package.loaded[names[1]] = {
				source_snapshot = function() return { status = "ok", content = ROWS } end,
				replace_source = function() refused = refused + 1; return false end,
			}
			with_files(ROWS, function(desk)
				reset(desk, worker_lost)
				helpers.assert_eq(refused, 2, "asked after the save, then after the restore")
				helpers.assert_eq(desk.files[Edit.ROWS], ROWS)
				helpers.assert_eq(desk.files[Edit.SETTINGS], KEYS)
				helpers.assert_eq(desk.logged("warn", "did not adopt the restored", Edit.ROWS), 1)
				helpers.assert_eq(desk.remap.settings_pending(), false)
			end)
		end)
	end)
end)
