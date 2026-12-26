--- tests/unit/keyboard/engine/settings_edit/test_admitted_source.lua

--- ==============================================================================
--- MODULE: Saving Over The Settings A Wizard Read
--- DESCRIPTION:
--- The first-run wizard checks the user's keys, then saves its own beside them.
--- It may replace only the two files it checked: when either changed since, the
--- keys the user has just set there are kept and the wizard says why. The other
--- cases are what is left of an edit refused before it started.
--- ==============================================================================

local helpers = require("tests.helpers")
package.loaded["tests.support.keyboard.settings_edit_fixture"] = nil
local Fixture = require("tests.support.keyboard.settings_edit_fixture")
local SETTINGS, ROWS, SOURCE = Fixture.SETTINGS, Fixture.ROWS, Fixture.SOURCE

local BACKUP = "/remap/wizard.backup"
local ROWS_SOURCE = "[tap_holds]\nenabled = true\n"
local CHANGED = "remap source changed after recommendation admission"
local ROWS_CHANGED = "remap rows changed after recommendation admission"

--- Saves the wizard's key over what its check read.
--- @param desk table
--- @param admitted any The receipt of that read.
--- @return any saved, string|nil detail
local function save(desk, admitted)
	package.loaded["keyboard.engine.runtime.defaults"].tap_hold = { [Fixture.KEY] = { "copy", "shift" } }
	desk.config.load_user_config = function() return Fixture.neutral_settings(), "ok", admitted end
	return desk.remap.save_recommended_keys({ keys = { Fixture.KEY }, path = SETTINGS, backup_path = BACKUP })
end

--- The receipt of an exact read of both files, some fields replaced.
local function receipt(changes, rows)
	local admitted = { path = SETTINGS, status = "ok", content = SOURCE,
		config = { status = "ok", content = ROWS_SOURCE } }
	for name, value in pairs(changes or {}) do admitted[name] = value end
	for name, value in pairs(rows or {}) do admitted.config[name] = value end
	return admitted
end





helpers.describe("the wizard's save over the settings it read", function()
	helpers.it("is refused when either file is not the one it read", function()
		local cases = {
			no_receipt = { 7, CHANGED },
			other_place = { receipt({ path = "/elsewhere" }), CHANGED },
			unreadable = { receipt({ status = "error" }), CHANGED, { [SETTINGS] = function() return nil, "error" end } },
			created_since = { receipt({ status = "absent" }), CHANGED },
			edited_since = { receipt({ content = "# before the edit\n" }), CHANGED },
			gone_since = { receipt(), CHANGED, { [SETTINGS] = function() return nil, "absent" end } },
			rows_created_since = { receipt(nil, { status = "absent" }), ROWS_CHANGED },
			rows_edited_since = { receipt(nil, { content = "# before the edit\n" }), ROWS_CHANGED },
			rows_gone_since = { receipt(), ROWS_CHANGED, { [ROWS] = function() return nil, "absent" end } },
		}
		Fixture.each(cases, function(desk, name, case)
			desk.files[ROWS] = ROWS_SOURCE
			desk.reads = case[3] or {}
			local saved, detail = save(desk, case[1])
			helpers.assert_eq({ saved, detail }, { false, case[2] }, name)
			helpers.assert_eq(#desk.saves, 0, name)
			helpers.assert_eq(desk.files, { [SETTINGS] = SOURCE, [ROWS] = ROWS_SOURCE }, name)
		end)
	end)

	helpers.it("is made when both files still are, present or absent", function()
		local cases = {
			both = { receipt(), { [SETTINGS] = SOURCE, [ROWS] = ROWS_SOURCE } },
			no_settings = { receipt({ status = "absent", content = "ignored" }), { [ROWS] = ROWS_SOURCE } },
			no_rows = { receipt(nil, { status = "absent", content = "ignored" }), { [SETTINGS] = SOURCE } },
			rows_not_read = { { path = SETTINGS, status = "ok", content = SOURCE }, { [SETTINGS] = SOURCE, [ROWS] = ROWS_SOURCE } },
			rows_word = { receipt({ config = 7 }), { [SETTINGS] = SOURCE, [ROWS] = ROWS_SOURCE } },
		}
		Fixture.each(cases, function(desk, name, case)
			desk.files = Fixture.clone(case[2])
			helpers.assert_eq({ save(desk, case[1]) }, { true }, name)
			helpers.assert_eq(#desk.saves, 1, name)
			helpers.assert_eq(desk.files[BACKUP], case[2][SETTINGS], name)
			helpers.assert_eq(desk.files[BACKUP .. ".config"], case[2][ROWS], name)
		end)
	end)
end)

helpers.describe("a remap edit refused before it started", function()
	helpers.it("leaves the owner that took over while it was worked out", function()
		Fixture.with_desk(function(desk)
			desk.config.prepare_copy_taps_to_chords = function()
				return setmetatable({ mod_combos_config = {}, mod_combos_enabled = true, settings = {} }, { __index = function()
					desk.force("_bulk_settings_transaction", { label = "another edit", phase = "candidate-persistence" })
					error("no count")
				end })
			end
			local on_done, received = desk.outcomes()
			helpers.assert_eq(desk.remap.copy_tap_actions_to_combos(on_done), false)
			Fixture.assert_outcome(received, { false, "candidate-construction-failed", 0 })
			helpers.assert_eq(desk.remap.settings_pending(), true)
		end)
	end)

	helpers.it("takes back no layer it did not make", function()
		local scope_layer = "keyboard.engine.layers.scope_layer"
		helpers.with_stub_scope({ scope_layer }, function()
			Fixture.with_desk(function(desk)
				local steps = 0
				local function step() steps = steps + 1; return true end
				package.loaded[scope_layer] = { import = function()
					return { prepare = step, restore = step, settled = function() end, receipt = function() end }
				end }
				desk.files[BACKUP] = "an earlier backup"
				local on_done, received = desk.outcomes()
				helpers.assert_eq(desk.remap.apply_scope({ scope = "tap_holds", mode = "recommended",
					backup_path = BACKUP }, on_done), false)
				Fixture.assert_outcome(received, { false, "backup-refused", 2 })
				helpers.assert_eq(steps, 0)
			end)
		end)
	end)

	helpers.it("counts no change when its edit counts none", function()
		Fixture.with_desk(function(desk)
			local _, apply = Fixture.upvalue(desk.remap.clear_combo_binding, "apply_bulk_settings_transaction")
			desk.regenerate_answers = { function(done) done(true, "ready"); return true end }
			local on_done, received = desk.outcomes()
			helpers.assert_eq(apply("An edit", function() end, on_done), true)
			Fixture.assert_outcome(received, { true, "ready", 0 })
		end)
	end)

	helpers.it("answers a caller that names no scope at all", function()
		Fixture.with_desk(function(desk)
			local on_done, received = desk.outcomes()
			helpers.assert_eq(desk.remap.apply_scope(nil, on_done), false)
			Fixture.assert_outcome(received, { false, "invalid-scope-request", 0 })
		end)
	end)

	helpers.it("lets one setting through once the failed deploy is made again", function()
		Fixture.with_desk(function(desk)
			local function loses(done) done(false, "worker-lost"); return true end
			desk.regenerate_answers = { loses, loses, function(done) done(true, "ready"); return true end }
			desk.remap.clear_all_bindings()
			helpers.assert_eq(desk.remap.settings_pending(), true)
			helpers.assert_eq(desk.remap.set_tap_hold_timeout(333), true)
			helpers.assert_eq(desk.regenerations, 3)
			helpers.assert_eq(desk.remap.get_tap_hold_timeout(), 333)
		end)
	end)
end)
