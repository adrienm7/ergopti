--- tests/unit/settings/preferences/test_delimiter_publication.lua

--- ==============================================================================
--- MODULE: Word-Delimiter Publication Guards
--- DESCRIPTION:
--- A save writes what the menu changed and nothing the file already holds or a
--- hand edit settled, keeps the user's records whole, and names every refusal.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.hotstrings.delimiter_world")
local Codec = require("core.text.engine.toml_codec")
local Writer = require("core.text.engine.toml_codec.writer")
local Shell = require("core.process.adapters.shell_runner")

local REFUSED = "error hotstrings.terminator_settings Word-delimiter settings "

--- One stored [[hotstrings.terminators]] record with its comment.
local function table_record(char, label)
	return '[[hotstrings.terminators]]\nkey = "custom_' .. char .. '"\nchar = "' .. char .. '"\nlabel = "' .. label
		.. '"\nconsume = true\n# written by hand\n'
end

--- Loads, applies a menu change, applies a hand edit, then expects a save that
--- has nothing left to write.
--- @param initial string
--- @param menu function menu(catalogue)
--- @param edited string Bytes the hand edit leaves.
local function assert_nothing_to_write(initial, menu, edited)
	World.run(initial, function(world)
		helpers.assert_true(world.settings.load())
		menu(world.catalogue)
		world.write(edited)
		local writes, committed = World.persist_counting(world)
		helpers.assert_eq({ writes, committed }, { 0, true })
		helpers.assert_eq(world.read(), edited)
	end)
end

--- The stored records after loading, one menu change, a hand edit and a save.
local function records_after(initial, menu, edited)
	local records
	World.run(initial, function(world)
		helpers.assert_true(world.settings.load())
		menu(world.catalogue)
		if edited then world.write(edited) end
		helpers.assert_true(world.settings.persist(), world.said())
		records = (Codec.decode(world.read()).hotstrings or {}).terminators
	end)
	return records
end

helpers.describe("word-delimiter settings: nothing to write", function()
	helpers.it("leaves a state the file already holds", function()
		assert_nothing_to_write("", function(catalogue) assert(catalogue.set_terminator_enabled("space", false)) end,
			"[hotstrings.terminator_states]\nspace = false\n")
	end)

	helpers.it("deletes no state the file no longer holds", function()
		assert_nothing_to_write("[hotstrings.terminator_states]\nslash = true\n",
			function(catalogue) assert(catalogue.set_terminator_enabled("slash", false)) end, "")
	end)

	helpers.it("leaves a consume choice the file already holds", function()
		assert_nothing_to_write("", function(catalogue) assert(catalogue.set_terminators_consume({ comma = true })) end,
			"[hotstrings.terminator_consume]\ncomma = true\n")
	end)

	helpers.it("deletes no consume choice the file no longer holds", function()
		assert_nothing_to_write("[hotstrings.terminator_consume]\ncomma = true\n",
			function(catalogue) assert(catalogue.set_terminators_consume({ comma = false })) end, "")
	end)

	helpers.it("adds no second copy of a delimiter written by hand", function()
		assert_nothing_to_write("", function(catalogue)
			assert(catalogue.add_custom_terminator("custom_¤", "¤", "¤", true))
		end, table_record("¤", "¤"))
	end)

	helpers.it("keeps a record already holding the menu's new label", function()
		assert_nothing_to_write(table_record("¤", "old"), function(catalogue)
			assert(catalogue.add_custom_terminator("custom_¤", "¤", "new", true))
		end, table_record("¤", "new"))
	end)

	helpers.it("deletes no list a hand edit already removed", function()
		assert_nothing_to_write(table_record("¤", "¤"),
			function(catalogue) assert(catalogue.remove_custom_terminator("custom_¤")) end, "")
	end)

	helpers.it("keeps an unusable value where the list was, on a state change", function()
		World.run(table_record("¤", "¤"), function(world)
			helpers.assert_true(world.settings.load())
			world.write('[hotstrings]\nterminators = "oops"\n')
			assert(world.catalogue.set_terminator_enabled("slash", true))
			helpers.assert_true(world.settings.persist())
			helpers.assert_eq(Codec.decode(world.read()).hotstrings.terminators, "oops")
		end)
	end)
end)

helpers.describe("word-delimiter settings: the user's records", function()
	for field, value in pairs({ char = "µ", label = "renamed", consume = false }) do
		helpers.it("writes a changed " .. field .. " once", function()
			local wanted = { key = "custom_¤", char = "¤", label = "¤", consume = true }
			wanted[field] = value
			helpers.assert_eq(records_after(table_record("¤", "¤"), function(catalogue)
				assert(catalogue.add_custom_terminator(wanted.key, wanted.char, wanted.label, wanted.consume))
			end), { wanted })
		end)
	end

	helpers.it("writes a delimiter that only changed its key", function()
		helpers.assert_eq(records_after(table_record("¤", "¤"), function(catalogue)
			assert(catalogue.remove_custom_terminator("custom_¤"))
			assert(catalogue.add_custom_terminator("custom_renamed", "¤", "¤", true))
		end), { { key = "custom_renamed", char = "¤", label = "¤", consume = true } })
	end)

	helpers.it("does not bring back a record a hand edit removed", function()
		helpers.assert_eq(records_after(table_record("¤", "¤") .. table_record("µ", "µ"), function(catalogue)
			assert(catalogue.add_custom_terminator("custom_☃", "☃", "snow", false))
		end, table_record("µ", "µ")), {
			{ key = "custom_µ", char = "µ", label = "µ", consume = true },
			{ key = "custom_☃", char = "☃", label = "snow", consume = false },
		})
	end)

	helpers.it("stores no state for an added delimiter left on", function()
		World.run("", function(world)
			helpers.assert_true(world.settings.load())
			assert(world.catalogue.add_custom_terminator("custom_¤", "¤", "¤", true))
			helpers.assert_true(world.settings.persist())
			helpers.assert_nil(Codec.decode(world.read()).hotstrings.terminator_states)
		end)
	end)

	for _, leaf in ipairs({ "terminator_states", "terminator_consume" }) do
		helpers.it("writes new " .. leaf .. " keys in alphabetical order", function()
			World.run("", function(world)
				helpers.assert_true(world.settings.load())
				local changes = {}
				local before = world.settings.snapshot()[leaf == "terminator_states" and "states" or "consume"]
				for key, value in pairs(before) do changes[key] = not value end
				local set = leaf == "terminator_states" and world.catalogue.set_terminators_enabled
					or world.catalogue.set_terminators_consume
				assert(set(changes))
				helpers.assert_true(world.settings.persist())
				local written = {}
				for key in world.read():gmatch("\n([%w_]+) = %a+") do written[#written + 1] = key end
				helpers.assert_true(#written > 5, world.read())
				local sorted = { unpack(written) }
				table.sort(sorted)
				helpers.assert_eq(written, sorted)
			end)
		end)
	end
end)

helpers.describe("word-delimiter settings: refused saves name their reason", function()
	--- Loads, toggles one delimiter and expects the save to fail.
	local function assert_refused(world, detail)
		helpers.assert_true(world.settings.load())
		assert(world.catalogue.set_terminator_enabled("slash", true))
		helpers.assert_eq(world.settings.persist(), false)
		World.assert_holds(world.said(), REFUSED .. "were not persisted: " .. detail)
	end

	helpers.it("passes on why the writer refused", function()
		World.run("", function(world)
			World.replacing(Writer, "batch_write", function() return false, "the file moved" end, function()
				assert_refused(world, "the file moved.")
			end)
		end)
	end)

	helpers.it("passes on what the writer raised", function()
		World.run("", function(world)
			World.replacing(Writer, "batch_write", function() error("writer broke", 0) end, function()
				assert_refused(world, "writer broke.")
			end)
		end)
	end)

	helpers.it("names a record that would hide the added delimiter", function()
		local hidden = table_record("¤", "¤")
		World.run("", function(world)
			helpers.assert_true(world.settings.load())
			assert(world.catalogue.add_custom_terminator("custom_¤", "¤", "other", true))
			world.write(hidden)
			helpers.assert_eq(world.settings.persist(), false)
			World.assert_holds(world.said(), "the pending custom delimiter is hidden by a retained record")
			helpers.assert_eq(world.read(), hidden)
		end)
	end)

	helpers.it("names a pending scope", function()
		World.run("", function(world)
			local Preferences = require("hotstrings.engine.matcher.preferences")
			assert(Preferences.acquire({}))
			helpers.assert_eq(world.settings.persist(), false)
			World.assert_holds(world.said(),
				REFUSED .. "refused: a hotstring configuration scope is still pending.")
		end)
	end)

	helpers.it("names a save before the first read", function()
		World.run("", function(world)
			helpers.assert_eq(world.settings.persist(), false)
			World.assert_holds(world.said(), REFUSED .. "refused: they were never read from config.toml.")
		end)
	end)
end)

helpers.describe("word-delimiter settings: the first save", function()
	--- Loads over an absent file at a chosen path and toggles one delimiter.
	local function at(path_of, body)
		World.run(nil, function(world)
			local Paths = require("settings.engine.paths")
			local path = path_of(world.path)
			World.replacing(Paths, "config", function() return path end, function()
				helpers.assert_true(world.settings.load())
				assert(world.catalogue.set_terminator_enabled("slash", true))
				body(world, path)
			end)
		end)
	end

	helpers.it("creates the missing folders and writes only the choice", function()
		at(function(path) return path .. ".d/new/config.toml" end, function(world, path)
			local committed = world.settings.persist()
			local handle = io.open(path, "r")
			local content = handle and handle:read("*a")
			if handle then handle:close() end
			os.remove(path)
			os.remove((path:gsub("/config%.toml$", "")))
			os.remove((path:gsub("/new/config%.toml$", "")))
			helpers.assert_true(committed, world.said())
			local lines = 0
			for line in content:gmatch("[^\n]+") do
				lines = lines + 1
				helpers.assert_true(line:match("^%[") or line:match("^#") or line:match("=") ~= nil, "stray: " .. line)
			end
			helpers.assert_true(lines >= 2, "a header and the choice: " .. content)
			helpers.assert_eq(Codec.decode(content).hotstrings.terminator_states, { slash = true })
		end)
	end)

	helpers.it("reports a folder it cannot create, with nothing on the daemon's error stream", function()
		-- /proc accepts no new folder, whoever asks.
		at(function() return "/proc/ergopti-absent/config.toml" end, function(world)
			local stream, original = world.path .. ".stderr", Shell.run
			local committed = World.replacing(Shell, "run", function(command)
				return original("{ " .. command .. "; } 2>" .. Shell.quote(stream))
			end, world.settings.persist)
			local handle = assert(io.open(stream, "r"))
			local printed = handle:read("*a")
			handle:close()
			os.remove(stream)
			helpers.assert_eq(committed, false)
			World.assert_holds(world.said(), REFUSED .. "were not persisted: the configuration folder cannot be created.")
			helpers.assert_eq(printed, "")
		end)
	end)
end)
