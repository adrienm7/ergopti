--- tests/unit/keyboard/test_pair_editor_commands.lua

--- ==============================================================================
--- MODULE: Commands Of The Pair Editor
--- DESCRIPTION:
--- The menu rows that act on every pair at once: the feature switch, the chord
--- delay and symmetry, « copy the taps to the chords », clear and recommended.
--- Each writes only what differs from the defaults and can be undone, and none
--- answers in a build whose settings it does not know.
--- ==============================================================================

local helpers = require("tests.helpers")
local Logger = require("core.logger.engine.shim")
local World = require("tests.unit.keyboard.pair_scope_world")

local GATE, DELAY, SYMMETRY = "category_enabled.key_combinations", "mod_combos.simultaneous_threshold_ms", "mod_combos.symmetric"
local CHORDS = World.SOURCE .. '[mod_combos.config.caps_lock_then_tab]\ncombo = "copy"\nfuture = 17\n'
local PUBLICATION = "Combination configuration publication refused."

local function settings(delay, symmetric) return { simultaneous_threshold_ms = delay, combo_symmetric = symmetric } end

local COMMANDS = {
	set_enabled = function(editor) return editor.set_enabled(false) end,
	set_chord_settings = function(editor) return editor.set_chord_settings(settings(75, true)) end,
	copy_taps_to_chords = function(editor) return editor.copy_taps_to_chords() end,
	clear = function(editor) return editor.apply("clear") end,
	recommended = function(editor) return editor.apply("recommended") end,
}

--- Asserts that a command was refused before typing was interrupted.
local function assert_not_started(world, run, label)
	local editor = world.editor()
	local _, asked = World.break_answer(world.combinations, "acquire_configuration", { answer = false }, math.huge)
	helpers.assert_eq(run(editor), false, label .. " is refused")
	helpers.assert_eq(asked(), 0, label .. ": no lease is taken")
	helpers.assert_eq(editor.pending(), false, label .. ": nothing is owed")
	World.assert_untouched(world, label)
end

helpers.describe("pair editor commands", function()
	helpers.it("switches the pairs off in the file and back on without a trace", function()
		local world = World.new()
		helpers.assert_eq(world.editor().set_enabled(false), true)
		helpers.assert_eq(world.document().category_enabled.key_combinations, false)
		helpers.assert_eq(world.pairs.enabled, false)
		World.assert_free(world, "the switch")
		helpers.assert_eq(world.editor({ backup_path = "/controlled/on.bak" }).set_enabled(true), true)
		helpers.assert_eq((world.document().category_enabled or {}).key_combinations, nil, "on is the default")
		helpers.assert_eq(world.pairs.enabled, true)
	end)
	helpers.it("writes the chord delay and symmetry, and removes them at their defaults", function()
		local world = World.new()
		helpers.assert_eq(world.editor().set_chord_settings(settings(75, true)), true)
		helpers.assert_eq(world.document().mod_combos, { simultaneous_threshold_ms = 75, symmetric = true })
		helpers.assert_eq({ world.pairs.delay, world.pairs.symmetric }, { 75, true })
		helpers.assert_eq(world.editor({ backup_path = "/controlled/default.bak" }).set_chord_settings(settings(100, false)), true)
		helpers.assert_eq(world.document().mod_combos or {}, {})
		helpers.assert_eq({ world.pairs.delay, world.pairs.symmetric }, { 100, false })
	end)
	helpers.it("clears the pairs of this keyboard and their parameters only", function()
		local world = World.new({ source = CHORDS })
		local editor = world.editor()
		helpers.assert_eq(editor.apply("clear"), true)
		local document = world.document()
		helpers.assert_eq(document.shortcuts.key_combination_taps, { future_then_tab = "future" })
		helpers.assert_eq(document.shortcuts.key_combination_holds or {}, {})
		helpers.assert_eq(document.mod_combos.config[World.PAIR], { future = 17 })
		helpers.assert_eq(document.gesture_parameters, { tap_key__tab__open_url = "https://foreign.example" })
		helpers.assert_eq(document.unrelated.keep, 42)
		helpers.assert_eq(world.pairs.taps[World.PAIR], "none")
		helpers.assert_eq(world.pairs.chords[World.PAIR], "none")
		helpers.assert_eq(editor.revert(), true)
		World.assert_untouched(world, "a cleared scope undone")
	end)
	helpers.it("writes the recommended slot of every pair", function()
		local world = World.new({ source = CHORDS })
		helpers.assert_eq(world.editor().apply("recommended"), true)
		helpers.assert_eq(world.pairs.taps, { [World.PAIR] = "copy", [World.REVERSE] = "copy" })
		helpers.assert_eq(world.pairs.holds, { [World.PAIR] = "alt", [World.REVERSE] = "alt" })
		helpers.assert_eq(world.pairs.chords, { [World.PAIR] = "none", [World.REVERSE] = "none" })
		helpers.assert_eq(world.parameters, { tap_key__tab__open_url = "https://foreign.example" })
	end)
end)




helpers.describe("pair editor commands at their limits", function()
	helpers.it("clears nothing when the pairs cannot be listed", function()
		local world = World.new()
		world.combinations.configuration_entries = nil
		helpers.assert_eq(world.editor().apply("clear"), true)
		World.assert_untouched(world, "pairs that cannot be listed")
	end)
	helpers.it("leaves a slot the settings declare one by one to its own declaration", function()
		-- The plan refuses a declared row given again as a dynamic one.
		local declarations = World.declarations()
		for _, path in ipairs({ "shortcuts.key_combination_taps.", "shortcuts.key_combination_holds." }) do
			for _, id in ipairs({ World.PAIR, World.REVERSE }) do
				table.insert(declarations.features, { path = path .. id, type = "string", default = "none", recommended = "none" })
			end
		end
		declarations.scopes.key_combinations.prefixes = { "shortcuts.key_combination_taps" }
		local world = World.new({ manifest = World.manifest(declarations) })
		helpers.assert_eq(world.editor().apply("clear"), true)
		helpers.assert_eq(world.pairs.taps[World.PAIR], "none")
		helpers.assert_eq(world.pairs.holds[World.PAIR], "shift", "the scope does not own this declared row")
	end)
	helpers.it("runs one command at a time", function()
		for name, run in pairs(COMMANDS) do
			local world = World.new()
			local editor, nested = world.editor(), nil
			local acquire = world.combinations.acquire_configuration
			world.combinations.acquire_configuration = function(token)
				world.combinations.acquire_configuration = acquire
				nested = { editor.pending(), run(editor), editor.retry_restore(), editor.revert(), editor.release() }
				return acquire(token)
			end
			helpers.assert_eq(run(editor), true, name)
			helpers.assert_eq(nested, { true, false, false, false, false }, name .. " is not entered twice")
			helpers.assert_eq(world.publications, 1, name)
			World.assert_free(world, name)
		end
	end)
	helpers.it("undoes one thing at a time", function()
		for _, owner in ipairs({ "revert", "retry_restore" }) do
			local world = World.new()
			local editor, nested = world.editor(), nil
			if owner == "retry_restore" then
				local repair = World.break_answer(world.gestures, "apply_parameter_configuration", { answer = false })
				helpers.assert_eq(COMMANDS.recommended(editor), false)
				repair()
			else helpers.assert_eq(COMMANDS.recommended(editor), true) end
			local apply = world.combinations.apply_configuration
			world.combinations.apply_configuration = function(...)
				world.combinations.apply_configuration = apply
				nested = { editor.pending(), editor.retry_restore(), editor.revert(), COMMANDS.clear(editor) }
				return apply(...)
			end
			helpers.assert_eq(editor[owner](), true, owner)
			helpers.assert_eq(nested, { true, false, false, false }, owner .. " is not entered twice")
			World.assert_untouched(world, owner)
			World.assert_free(world, owner)
		end
	end)
end)




helpers.describe("pair editor copy of the taps to the chords", function()
	helpers.it("gives each pair its tap as a chord", function()
		local world = World.new({ source = CHORDS })
		helpers.assert_eq(world.editor().copy_taps_to_chords(), true)
		helpers.assert_eq(world.document().mod_combos.config[World.PAIR], { combo = "open_url", future = 17 })
		helpers.assert_eq(world.pairs.chords, { [World.PAIR] = "open_url", [World.REVERSE] = "none" })
		World.assert_free(world, "a copy")
	end)
	helpers.it("succeeds without touching the file when no chord changes", function()
		for label, source in pairs({ ["no file"] = false, ["no tap"] = "[unrelated]\nkeep = 42\n",
			["taps already copied"] = World.SOURCE .. '[mod_combos.config.caps_lock_then_tab]\ncombo = "open_url"\n' }) do
			local world = World.new({ source = source })
			local editor = world.editor()
			helpers.assert_eq(editor.copy_taps_to_chords(), true, label)
			helpers.assert_eq(world.publications, 0, label .. ": nothing is written")
			helpers.assert_eq(world.bytes[World.BACKUP], nil, label .. ": no backup is made")
			helpers.assert_eq(editor.pending(), false, label)
			World.assert_untouched(world, label)
			World.assert_free(world, label)
			helpers.assert_eq(COMMANDS.recommended(editor), true, label .. ": the editor stays usable")
		end
	end)
	helpers.it("leaves the chord of a tap no chord can run and names the pair in the log", function()
		local source = CHORDS:gsub('"open_url"\nfuture_then_tab', '"one_shot_shift"\ntab_then_caps_lock = "copy"\nfuture_then_tab')
		local world = World.new({ source = source })
		local warn, lines = Logger.warn, {}
		Logger.warn = function(module, message, ...) lines[#lines + 1] = { module, string.format(message, ...) } end
		local called, committed = pcall(world.editor().copy_taps_to_chords)
		Logger.warn = warn
		helpers.assert_true(called, tostring(committed))
		helpers.assert_eq(committed, true)
		helpers.assert_eq(world.pairs.chords, { [World.PAIR] = "copy", [World.REVERSE] = "copy" })
		helpers.assert_eq(#lines, 1)
		helpers.assert_eq(lines[1][1], "keyboard.engine.keys.combinations_scope")
		helpers.assert_true(lines[1][2]:find(World.PAIR, 1, true) ~= nil and lines[1][2]:find("one_shot_shift", 1, true) ~= nil,
			"the pair and its tap are named: " .. lines[1][2])
	end)
	helpers.it("accepts a stored chord no tap may hold, and refuses an unknown action", function()
		local kept = World.new({ source = World.SOURCE .. '[mod_combos.config.tab_then_caps_lock]\ncombo = "alt_tab_monitor"\n' })
		helpers.assert_eq(kept.editor().copy_taps_to_chords(), true)
		helpers.assert_eq(kept.pairs.chords, { [World.PAIR] = "open_url", [World.REVERSE] = "none" })
		for label, source in pairs({ tap = World.SOURCE:gsub('"open_url"', '"teleport"', 1),
			chord = CHORDS:gsub('combo = "copy"', 'combo = "teleport"') }) do
			local world = World.new({ source = source })
			local editor = world.editor()
			local committed, detail = editor.copy_taps_to_chords()
			helpers.assert_eq({ committed, detail }, { false, PUBLICATION }, "an unknown " .. label)
			World.assert_untouched(world, "an unknown " .. label)
			World.assert_free(world, "an unknown " .. label)
		end
	end)
	helpers.it("asks every pair whether it accepts an action", function()
		local world = World.new()
		local validate = world.combinations.validate_slot
		world.combinations.validate_slot = function(kind, id, value)
			return validate(kind, id, value) and not (id == World.REVERSE and value == "open_url")
		end
		helpers.assert_eq(world.editor().copy_taps_to_chords(), false, "one pair refuses the action")
		World.assert_untouched(world, "a tap one pair refuses")
	end)
end)




helpers.describe("pair editor in a build that lacks its settings", function()
	--- A manifest whose rows were changed, or which lost one of its functions.
	local function manifest(change, missing)
		local declarations = World.declarations()
		for _, entry in ipairs(declarations.features) do
			if change and entry.path == change.path then entry[change.field] = change.value end
		end
		local result = World.manifest(declarations)
		if change and change.absent then
			local find = result.find_entry_by_path
			result.find_entry_by_path = function(path) if path ~= change.absent then return find(path) end end
		end
		if missing then result[missing] = nil end
		return result
	end
	local CHORD_COMMANDS = { "set_chord_settings", "copy_taps_to_chords", "clear", "recommended" }
	helpers.it("does not switch a feature declared otherwise than on by default", function()
		for label, broken in pairs({ ["no row"] = manifest({ absent = GATE }), ["no reader"] = manifest(nil, "find_entry_by_path"),
			["no writer"] = manifest(nil, "sparse_operation"), ["a number"] = manifest({ path = GATE, field = "type", value = "number" }),
			["off by default"] = manifest({ path = GATE, field = "default", value = false }) }) do
			assert_not_started(World.new({ manifest = broken }), COMMANDS.set_enabled, "the switch with " .. label)
		end
	end)
	helpers.it("runs no chord command without both chord settings and their types", function()
		for label, broken in pairs({ ["no delay"] = manifest({ absent = DELAY }), ["no symmetry"] = manifest({ absent = SYMMETRY }),
			["no reader"] = manifest(nil, "find_entry_by_path"), ["no writer"] = manifest(nil, "sparse_operation"),
			["a textual delay"] = manifest({ path = DELAY, field = "type", value = "string" }),
			["a textual symmetry"] = manifest({ path = SYMMETRY, field = "type", value = "string" }) }) do
			for _, name in ipairs(CHORD_COMMANDS) do
				assert_not_started(World.new({ manifest = broken }), COMMANDS[name], name .. " with " .. label)
			end
		end
	end)
	helpers.it("copies nothing when the pairs or the chord settings cannot be listed", function()
		for _, name in ipairs({ "configuration_entries", "chord_settings" }) do
			local world = World.new()
			world.combinations[name] = nil
			assert_not_started(world, COMMANDS.copy_taps_to_chords, "a copy without " .. name)
		end
	end)
	helpers.it("refuses values of another kind", function()
		for label, run in pairs({
			["a textual switch"] = function(editor) return editor.set_enabled("false") end,
			["an absent switch"] = function(editor) return editor.set_enabled(nil) end,
			["an unknown mode"] = function(editor) return editor.apply("restore") end,
			["no mode"] = function(editor) return editor.apply() end,
			["no settings"] = function(editor) return editor.set_chord_settings("75") end,
			["settings with a metatable"] = function(editor) return editor.set_chord_settings(setmetatable(settings(75, true), {})) end,
			["a delay of zero"] = function(editor) return editor.set_chord_settings(settings(0, true)) end,
			["a textual delay"] = function(editor) return editor.set_chord_settings(settings("75", true)) end,
			["a textual symmetry"] = function(editor) return editor.set_chord_settings(settings(75, "true")) end,
			["an unknown setting"] = function(editor)
				return editor.set_chord_settings({ simultaneous_threshold_ms = 75, combo_symmetric = true, enabled = false })
			end,
		}) do assert_not_started(World.new(), run, label) end
	end)
	helpers.it("refuses to open on owners that lack a function", function()
		local open = require("keyboard.engine.keys.combinations_scope").new
		for _, options in ipairs({ 7, "options" }) do
			local opened, refusal = pcall(open, options)
			helpers.assert_eq(opened, false)
			helpers.assert_true(tostring(refusal):find("assertion failed!", 1, true) ~= nil, "checked before any owner is opened: " .. tostring(refusal))
		end
		for _, name in ipairs({ "acquire_configuration", "release_configuration", "acquire_delivery_fence", "owns_delivery_fence",
			"release_delivery_fence", "owns_configuration", "configuration_domain", "validate_slot", "configuration_snapshot",
			"configuration_source", "configuration_source_matches", "capture_edit_source", "configuration_candidate",
			"apply_configuration" }) do
			local world = World.new()
			world.combinations[name] = nil
			local opened, refusal = pcall(world.editor)
			helpers.assert_eq(opened, false, "an editor without " .. name)
			helpers.assert_true(tostring(refusal):find("combination configuration owner is incomplete", 1, true) ~= nil, tostring(refusal))
		end
	end)
end)
