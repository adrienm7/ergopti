--- tests/unit/keyboard/test_pair_editor_rows.lua

--- ==============================================================================
--- MODULE: Rows The Pair Editor Accepts
--- DESCRIPTION:
--- The pair editor writes the taps, holds, chords and action parameters of the
--- pairs this keyboard has, and nothing else of config.toml. It refuses to write
--- over a file that changed since the menu read it.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.unit.keyboard.pair_scope_world")

local CHORDS = World.SOURCE .. '[mod_combos.config.caps_lock_then_tab]\ncombo = "copy"\nfuture = 17\n'
local PAIR_BINDING = "combination__" .. World.PAIR

--- Asserts that an edit was refused before anything was written or backed up.
local function assert_refused(world, editor, committed, label)
	helpers.assert_eq(committed, false, label .. " is refused")
	helpers.assert_eq(world.publications, 0, label .. ": nothing is written")
	helpers.assert_eq(world.bytes[World.BACKUP], nil, label .. ": no backup is left")
	helpers.assert_eq(editor.pending(), false, label .. ": nothing is owed")
	World.assert_untouched(world, label)
	World.assert_free(world, label)
end

helpers.describe("pair editor rows", function()
	helpers.it("writes the four slots of a pair, applies them and keeps the previous file", function()
		local world = World.new()
		local editor = world.editor()
		helpers.assert_eq(editor.edit({ World.row("tap", "copy"), World.row("hold", "alt"), World.row("combo", "alt_tab_monitor"),
			World.row("parameter", "https://new.example") }), true)
		local document = world.document()
		helpers.assert_eq(document.shortcuts.key_combination_taps, { caps_lock_then_tab = "copy", future_then_tab = "future" })
		helpers.assert_eq(document.shortcuts.key_combination_holds, { caps_lock_then_tab = "alt" })
		helpers.assert_eq(document.mod_combos.config[World.PAIR].combo, "alt_tab_monitor")
		helpers.assert_eq(document.gesture_parameters, { [World.PARAMETER] = "https://new.example",
			tap_key__tab__open_url = "https://foreign.example" })
		helpers.assert_eq(document.unrelated.keep, 42)
		helpers.assert_eq(world.pairs.taps[World.PAIR], "copy")
		helpers.assert_eq(world.pairs.holds[World.PAIR], "alt")
		helpers.assert_eq(world.pairs.chords[World.PAIR], "alt_tab_monitor")
		helpers.assert_eq(world.parameters, document.gesture_parameters)
		helpers.assert_eq(world.bytes[World.BACKUP], World.SOURCE, "the previous file is kept beside it")
		World.assert_free(world, "a committed edit")
		helpers.assert_eq(editor.pending(), false)
	end)
	helpers.it("deletes the four slots of a pair and nothing beside them", function()
		local world = World.new({ source = CHORDS })
		helpers.assert_eq(world.editor().edit({ World.row("tap"), World.row("hold"), World.row("combo"), World.row("parameter") }), true)
		local document = world.document()
		helpers.assert_eq(document.shortcuts.key_combination_taps, { future_then_tab = "future" })
		helpers.assert_eq(document.mod_combos.config[World.PAIR], { future = 17 })
		helpers.assert_eq(document.gesture_parameters, { tap_key__tab__open_url = "https://foreign.example" })
		helpers.assert_eq(world.pairs.taps[World.PAIR], "none")
		helpers.assert_eq(world.pairs.holds[World.PAIR], "none")
		helpers.assert_eq(world.pairs.chords[World.PAIR], "none")
		helpers.assert_eq(world.parameters, { tap_key__tab__open_url = "https://foreign.example" })
	end)
	helpers.it("undoes a committed edit once, and only while its file is untouched", function()
		local world = World.new()
		local editor = world.editor()
		helpers.assert_eq(editor.revert(), false, "nothing was committed yet")
		helpers.assert_eq(editor.edit({ World.row("tap", "copy") }), true)
		helpers.assert_eq(editor.revert(), true)
		World.assert_untouched(world, "an undone edit")
		World.assert_free(world, "an undone edit")
		helpers.assert_eq(editor.revert(), false, "an edit is undone once")

		local other = world.editor({ backup_path = "/controlled/other.bak" })
		helpers.assert_eq(other.edit({ World.row("tap", "copy") }), true)
		helpers.assert_eq(other.release(), true)
		helpers.assert_eq(other.revert(), false, "a released edit is final")
		helpers.assert_eq(world.document().shortcuts.key_combination_taps[World.PAIR], "copy")
	end)
	helpers.it("creates the file for the first pair", function()
		local world = World.new({ source = false })
		local editor = world.editor()
		helpers.assert_eq(editor.edit({ World.row("tap", "copy") }), true)
		helpers.assert_eq(world.document(), { shortcuts = { key_combination_taps = { [World.PAIR] = "copy" } } })
		helpers.assert_eq(world.bytes[World.BACKUP], nil, "there was no file to keep")
		helpers.assert_eq(editor.revert(), true)
		helpers.assert_eq(world.bytes[World.PATH], nil, "undoing it removes the file again")
		World.assert_untouched(world, "a first edit undone")
	end)
	helpers.it("writes the rows as they were when the edit was asked", function()
		local world = World.new()
		local row = World.row("tap", "copy")
		local acquire = world.combinations.acquire_configuration
		world.combinations.acquire_configuration = function(token)
			row.value = "one_shot_shift"
			return acquire(token)
		end
		helpers.assert_eq(world.editor().edit({ row }), true)
		helpers.assert_eq(world.pairs.taps[World.PAIR], "copy")
	end)
end)




-- Every row below names something the editor does not own, or a value its slot
-- cannot take.
local REFUSED = {
	["a pair this keyboard lacks"] = { section = "shortcuts.key_combination_taps", key = "future_then_tab", value = "copy" },
	["the deletion of a pair this keyboard lacks"] = { section = "shortcuts.key_combination_taps", key = "future_then_tab", delete = true },
	["an unknown tap action"] = World.row("tap", "teleport"),
	["a hold as a tap action"] = World.row("tap", "shift"),
	["a chord-only action as a tap"] = World.row("tap", "alt_tab_monitor"),
	["a tap action as a hold"] = World.row("hold", "copy"),
	["a tap-only action as a chord"] = World.row("combo", "one_shot_shift"),
	["the chord of a pair this keyboard lacks"] = { section = "mod_combos.config.future_then_tab", key = "combo", value = "copy" },
	["the deletion of the chord of a pair this keyboard lacks"] = { section = "mod_combos.config.future_then_tab", key = "combo", delete = true },
	["another field of a chord"] = { section = "mod_combos.config." .. World.PAIR, key = "future", value = "copy" },
	["the deletion of another field of a chord"] = { section = "mod_combos.config." .. World.PAIR, key = "future", delete = true },
	["a chord section without a pair"] = { section = "mod_combos.config", key = "combo", value = "copy" },
	["a chord section deeper than a pair"] = { section = "mod_combos.config." .. World.PAIR .. ".more", key = "combo", value = "copy" },
	["the deletion of a chord section deeper than a pair"] = { section = "mod_combos.config." .. World.PAIR .. ".more", key = "combo", delete = true },
	["another table of the chords"] = { section = "mod_combos.other." .. World.PAIR, key = "combo", delete = true },
	["the chord of another feature"] = { section = "other.config." .. World.PAIR, key = "combo", delete = true },
	["a section that is no path"] = { section = "mod_combos..config", key = "combo", value = "copy" },
	["the parameter of another feature"] = { section = "gesture_parameters", key = "tap_key__tab__open_url", value = "https://new.example" },
	["the deletion of the parameter of another feature"] = { section = "gesture_parameters", key = "tap_key__tab__open_url", delete = true },
	["the parameter of a pair this keyboard lacks"] = { section = "gesture_parameters", key = "combination__future_then_tab__open_url", value = "https://new.example" },
	["a parameter of an action that takes none"] = { section = "gesture_parameters", key = PAIR_BINDING .. "__copy", value = "https://new.example" },
	["a refused parameter value"] = World.row("parameter", "not an address"),
	["a foreign section"] = { section = "unrelated", key = "keep", value = "copy" },
	["a foreign section naming a pair parameter"] = { section = "unrelated", key = World.PARAMETER, value = "https://new.example" },
	["the deletion in a foreign section"] = { section = "unrelated", key = "keep", delete = true },
	["a boolean value"] = { section = "shortcuts.key_combination_taps", key = World.PAIR, value = true },
	["an ordinary shortcut with its intent"] = { section = "shortcuts.keyboard", key = "ctrl_k", value = "copy", intent = "assign" },
}

helpers.describe("pair editor refusals", function()
	helpers.it("refuses rows it does not own and values their slot cannot take", function()
		for label, row in pairs(REFUSED) do
			for _, rows in ipairs({ { row }, { World.row("tap", "copy"), row } }) do
				local world = World.new({ source = CHORDS })
				local editor = world.editor()
				assert_refused(world, editor, editor.edit(rows), label)
			end
		end
	end)
	helpers.it("refuses what is not a dense list of rows before taking any lease", function()
		local row = World.row("tap", "copy")
		for label, rows in pairs({ ["no list"] = "copy", ["an empty list"] = {}, ["a sparse list"] = { [1] = row, [3] = row },
			["a list with a metatable"] = setmetatable({ row }, {}), ["a row that is no table"] = { "copy" } }) do
			local world = World.new()
			local editor = world.editor()
			local _, asked = World.break_answer(world.combinations, "acquire_configuration", { answer = false }, math.huge)
			assert_refused(world, editor, editor.edit(rows), label)
			helpers.assert_eq(asked(), 0, label .. ": typing is not interrupted")
		end
	end)
	helpers.it("refuses a chord when this build declares no chord settings", function()
		local declarations = World.declarations()
		table.remove(declarations.features)
		for label, value in pairs({ written = "copy", deleted = false }) do
			local world = World.new({ source = CHORDS, manifest = World.manifest(declarations) })
			local editor = world.editor()
			assert_refused(world, editor, editor.edit({ World.row("combo", value or nil) }), "a chord " .. label)
		end
	end)
	helpers.it("reports the refusal of a parameter whose owner answers no binding", function()
		local world = World.new()
		local editor = world.editor()
		World.break_answer(world.gestures, "split_action_parameter_key", { answer = nil })
		assert_refused(world, editor, editor.edit({ World.row("parameter", "https://new.example") }), "a key of no binding")
	end)
	helpers.it("refuses a parameter whose action or kind the owner cannot name", function()
		for name, answer in pairs({ get_action_parameter_spec = true, configuration_domain = "tap_key" }) do
			local world = World.new()
			local editor = world.editor()
			World.break_answer(name == "configuration_domain" and world.combinations or world.gestures, name, { answer = answer })
			assert_refused(world, editor, editor.edit({ World.row("parameter", "https://new.example") }), name)
		end
	end)
end)




helpers.describe("pair editor opened on a file that changed since", function()
	--- What the menu read when it was drawn.
	local function receipt(changes)
		local expected = { path = World.PATH, status = "ok", content = World.SOURCE, guard = function() return true end }
		for key, value in pairs(changes or {}) do expected[key] = value end
		return expected
	end
	helpers.it("writes when the file is still the one the menu read", function()
		local world = World.new()
		helpers.assert_eq(world.editor({ expected_source = receipt() }).edit({ World.row("tap", "copy") }), true)
		helpers.assert_eq(world.pairs.taps[World.PAIR], "copy")
		local empty = World.new({ source = false })
		local absent = { path = World.PATH, status = "absent", guard = function() return true end }
		helpers.assert_eq(empty.editor({ expected_source = absent }).edit({ World.row("tap", "copy") }), true)
		helpers.assert_eq(empty.pairs.taps[World.PAIR], "copy")
	end)
	helpers.it("refuses every difference with the file the menu read", function()
		for label, expected in pairs({
			["another path"] = receipt({ path = "/controlled/other.toml" }),
			["another state"] = receipt({ status = "absent" }),
			["other bytes"] = receipt({ content = World.SOURCE .. "# edited by hand\n" }),
		}) do
			local world = World.new()
			local editor = world.editor({ expected_source = expected })
			assert_refused(world, editor, editor.edit({ World.row("tap", "copy") }), label)
		end
	end)
	helpers.it("refuses a menu whose own proof is gone, without interrupting typing", function()
		for label, guard in pairs({ ["a stale proof"] = function() return false end, ["a vague proof"] = function() return "yes" end,
			["a failing proof"] = function() error("PRIVATE PROOF FAILURE") end }) do
			local world = World.new()
			local editor = world.editor({ expected_source = receipt({ guard = guard }) })
			local _, asked = World.break_answer(world.combinations, "acquire_configuration", { answer = false }, math.huge)
			assert_refused(world, editor, editor.edit({ World.row("tap", "copy") }), label)
			helpers.assert_eq(asked(), 0, label .. ": no lease is taken")
			assert_refused(world, editor, editor.edit({ World.row("tap", "copy") }), label .. " asked again")
		end
	end)
	helpers.it("refuses a file edited by hand while the keyboard still runs the old one", function()
		local world = World.new()
		local foreign = World.SOURCE:gsub("https://old.example", "https://hand.example")
		world.bytes[World.PATH] = foreign
		helpers.assert_eq(world.editor().edit({ World.row("tap", "copy") }), false)
		helpers.assert_eq(world.bytes[World.PATH], foreign, "the hand edit is kept")
		helpers.assert_eq(world.parameters, world.initial_parameters)
		World.assert_free(world, "a hand edit")
	end)
	helpers.it("keeps a hand edit made while the pairs are being applied", function()
		for _, name in ipairs({ "apply_parameter_configuration", "configuration_candidate" }) do
			local world = World.new()
			local owner = name == "configuration_candidate" and world.combinations or world.gestures
			local original, foreign = owner[name], World.SOURCE .. "# edited meanwhile\n"
			owner[name] = function(...)
				world.bytes[World.PATH] = foreign
				return original(...)
			end
			local _, applied = World.break_answer(world.combinations, "apply_configuration", { answer = false }, math.huge)
			local editor = world.editor()
			helpers.assert_eq(editor.edit({ World.row("tap", "copy") }), false, name)
			helpers.assert_eq(world.bytes[World.PATH], foreign, name .. ": the hand edit is kept")
			helpers.assert_eq(world.pairs, world.initial_pairs, name .. ": the old pairs are back")
			helpers.assert_eq(editor.pending(), false, name)
			helpers.assert_true(applied() > 0, name .. ": the old pairs were installed again")
		end
	end)
	helpers.it("undoes the pairs when the disk refuses the file or its backup", function()
		for _, path in ipairs({ World.PATH, World.BACKUP }) do
			local world = World.new()
			world.refused_path = path
			local editor = world.editor()
			helpers.assert_eq(editor.edit({ World.row("tap", "copy") }), false, path)
			helpers.assert_eq(editor.pending(), false, path)
			World.assert_untouched(world, path)
			World.assert_free(world, path)
		end
	end)
end)
