--- tests/unit/settings/preferences/test_delimiter_runtime.lua

--- ==============================================================================
--- MODULE: Word-Delimiter Runtime Refusals
--- DESCRIPTION:
--- What a load, an adoption or a restoration answers when the file cannot be
--- used or the catalogue refuses, and what the next save then writes.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.hotstrings.delimiter_world")
local Codec = require("core.text.engine.toml_codec")

local OWNER = "error hotstrings.terminator_settings "
local RECORD = '[hotstrings]\nterminators = [{ key = "custom_¤", char = "¤", label = "¤", consume = true }]\n'
local SLASH_ON = "[hotstrings.terminator_states]\nslash = true\n"

--- The stored states, an absent table read as none.
local function states(world)
	return (Codec.decode(world.read()).hotstrings or {}).terminator_states or {}
end

helpers.describe("word-delimiter settings: a file that cannot be used", function()
	helpers.it("names a malformed file, and saves once it is repaired", function()
		World.run("[hotstrings\n", function(world)
			helpers.assert_eq(world.settings.load(), false)
			World.assert_holds(world.said(), OWNER .. "Word-delimiter settings were not loaded: ")
			World.assert_holds(world.said(), "word-delimiter settings are malformed")
			world.write("")
			assert(world.catalogue.set_terminator_enabled("slash", true))
			helpers.assert_true(world.settings.persist(), "the failed load still knows what the menu changed")
			helpers.assert_eq(states(world).slash, true)
		end)
	end)

	helpers.it("names a file it cannot read", function()
		World.run(nil, function(world)
			-- A folder where the file is expected: present, and not readable as one.
			assert(require("core.process.adapters.shell_runner").run(
				require("core.process.engine.system_commands").path("mkdir") .. " '" .. world.path .. "'"))
			local loaded = world.settings.load()
			os.remove(world.path)
			helpers.assert_eq(loaded, false)
			World.assert_holds(world.said(), "word-delimiter settings are unreadable: ")
		end)
	end)

	helpers.it("says how much it loaded", function()
		World.run(RECORD .. SLASH_ON .. "space = false\n", function(world)
			helpers.assert_true(world.settings.load())
			World.assert_holds(world.said(), "info hotstrings.terminator_settings Loaded 2 word-delimiter state(s) "
				.. "and 1 custom delimiter(s).")
		end)
	end)
end)

helpers.describe("word-delimiter settings: a catalogue refusal", function()
	for _, step in ipairs({ "remove_custom_terminator", "add_custom_terminator", "set_terminators_enabled",
		"set_terminators_consume" }) do
		helpers.it("is reported by load, adoption and restoration when " .. step .. " refuses", function()
			World.run(RECORD, function(world)
				helpers.assert_true(world.settings.load())
				local snapshot = world.settings.snapshot()
				local document = Codec.decode(RECORD)
				World.replacing(world.catalogue, step, function() return false end, function()
					helpers.assert_eq(world.settings.load(), false, "load")
					helpers.assert_eq(world.settings.adopt_configuration(document), false, "adoption")
					helpers.assert_eq(world.settings.restore_configuration(snapshot), false, "restoration")
				end)
				World.assert_holds(world.said(), OWNER .. "The word-delimiter catalogue refused the configured settings.")
				World.assert_holds(world.said(), OWNER .. "The word-delimiter catalogue refused the candidate settings.")
			end)
		end)
	end

	helpers.it("still lets the next save write what the menu changed", function()
		World.run("", function(world)
			World.replacing(world.catalogue, "set_terminators_enabled", function() return false end, function()
				helpers.assert_eq(world.settings.load(), false)
			end)
			assert(world.catalogue.set_terminator_enabled("slash", true))
			helpers.assert_true(world.settings.persist())
			helpers.assert_eq(states(world).slash, true)
		end)
	end)
end)

helpers.describe("word-delimiter settings: snapshots and scope publications", function()
	helpers.it("keeps consume choices of shipped delimiters only", function()
		World.run(RECORD, function(world)
			helpers.assert_true(world.settings.load())
			local snapshot = world.settings.snapshot()
			helpers.assert_eq(snapshot.states["custom_¤"], true)
			helpers.assert_nil(snapshot.consume["custom_¤"], "a user's delimiter carries it in its record")
		end)
	end)

	helpers.it("refuses a snapshot missing any of its parts", function()
		World.run(nil, function(world)
			for _, snapshot in ipairs({ { custom = {}, consume = {} }, { states = {}, consume = {} },
				{ states = {}, custom = {} } }) do
				helpers.assert_eq(world.settings.restore_configuration(snapshot), false)
			end
			helpers.assert_eq(world.settings.restore_configuration("snapshot"), false)
		end)
	end)

	helpers.it("saves against an adopted candidate the scope then published", function()
		World.run("", function(world)
			helpers.assert_true(world.settings.load())
			helpers.assert_true(world.settings.adopt_configuration(Codec.decode(SLASH_ON)))
			world.write(SLASH_ON)
			assert(world.catalogue.set_terminator_enabled("slash", false))
			helpers.assert_true(world.settings.persist())
			helpers.assert_nil(states(world).slash, "back on its default, the published key goes")
		end)
	end)

	helpers.it("saves against the restored runtime after a refused publication", function()
		World.run(SLASH_ON, function(world)
			helpers.assert_true(world.settings.load())
			local snapshot = world.settings.snapshot()
			helpers.assert_true(world.settings.adopt_configuration({}))
			helpers.assert_true(world.settings.restore_configuration(snapshot))
			assert(world.catalogue.set_terminator_enabled("slash", false))
			helpers.assert_true(world.settings.persist())
			helpers.assert_nil(states(world).slash)
		end)
	end)
end)
