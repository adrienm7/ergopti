--- tests/unit/settings/preferences/test_delimiter_entries.lua

--- ==============================================================================
--- MODULE: Unusable Word-Delimiter Entries
--- DESCRIPTION:
--- Each way a stored delimiter record, state or consume choice can be unusable:
--- the warning names the entry and why, the cleanup is not told to keep it, and
--- the usable entries beside it are still read.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.hotstrings.delimiter_world")

local USABLE = { key = "custom_¤", char = "¤", label = "¤", consume = true }

--- The usable record with some fields replaced.
local function record(changes)
	local out = {}
	for key, value in pairs(USABLE) do out[key] = value end
	for key, value in pairs(changes) do out[key] = value end
	return out
end

--- Reads a document the way the cleanup does.
--- @return table marked Sorted dotted paths the owner claims.
local function marked_by(world, document)
	local marked = {}
	world.settings.mark_config_reads(document, function(...) marked[#marked + 1] = table.concat({ ... }, ".") end)
	table.sort(marked)
	return marked
end

--- Asserts the warning for one unusable entry.
local function assert_named(world, path, detail)
	World.assert_holds(world.said(), "'" .. path .. "' ignored (" .. detail .. ")")
end

helpers.describe("word-delimiter settings: unusable custom records", function()
	for _, case in ipairs({
		{ "a text entry", "custom", "a delimiter record is expected" },
		{ "an empty key", record({ key = "" }), "a delimiter needs a text key" },
		{ "a numeric key", record({ key = 7 }), "a delimiter needs a text key" },
		{ "a shipped key", record({ key = "space" }), "'space' is a built-in delimiter" },
		{ "two characters", record({ char = "ab" }), "a delimiter is one character" },
		{ "an empty label", record({ label = "" }), "a delimiter needs a label" },
		{ "a numeric label", record({ label = 7 }), "a delimiter needs a label" },
		{ "a text consume", record({ consume = "yes" }), "consume is true or false" },
		{ "a shipped character", record({ char = "," }), "',' is already a delimiter" },
	}) do
		helpers.it("names " .. case[1] .. " and offers the list for cleanup", function()
			World.run(nil, function(world)
				local document = { hotstrings = { terminators = { case[2] } } }
				helpers.assert_eq(marked_by(world, document), {}, "a list with no usable record is not kept")
				World.assert_holds(world.said(), "ignored (" .. case[3] .. ")")
				helpers.assert_true(world.said():find("hotstrings.terminators", 1, true) ~= nil, world.said())
			end)
		end)
	end

	for _, case in ipairs({
		{ "a repeated key", record({ char = "µ" }), "'custom_¤' is defined twice" },
		{ "a repeated character", record({ key = "custom_2" }), "'¤' is already a delimiter" },
	}) do
		helpers.it("names " .. case[1] .. " beside the record that keeps the list", function()
			World.run(nil, function(world)
				local document = { hotstrings = { terminators = { USABLE, case[2] } } }
				helpers.assert_eq(marked_by(world, document), { "hotstrings.terminators" })
				World.assert_holds(world.said(), "ignored (" .. case[3] .. ")")
			end)
		end)
	end

	helpers.it("keeps an empty list without a warning", function()
		World.run(nil, function(world)
			helpers.assert_eq(marked_by(world, { hotstrings = { terminators = {} } }), { "hotstrings.terminators" })
			helpers.assert_eq(marked_by(world, { hotstrings = {} }), {})
			helpers.assert_eq(world.said(), "")
		end)
	end)

	for _, case in ipairs({ { "a text", "none" }, { "a number", 3 }, { "a keyed table", { first = USABLE } } }) do
		helpers.it("reads " .. case[1] .. " where the list belongs as no list", function()
			World.run(nil, function(world)
				local document = { hotstrings = { terminators = case[2] } }
				helpers.assert_eq(marked_by(world, document), {})
				assert_named(world, "hotstrings.terminators", "a list of delimiters is expected here")
				helpers.assert_true(world.settings.adopt_configuration(document))
				helpers.assert_eq(world.settings.snapshot().custom, {})
			end)
		end)
	end
end)

helpers.describe("word-delimiter settings: unusable states and consume choices", function()
	helpers.it("names each unusable leaf and claims each usable one", function()
		World.run(nil, function(world)
			local marked = marked_by(world, { hotstrings = {
				terminator_states = { slash = true, retired = true, space = "no" },
				terminator_consume = { comma = true, retired = true, period = "yes" },
			} })
			helpers.assert_eq(marked, { "hotstrings.terminator_consume.comma", "hotstrings.terminator_states.slash" })
			assert_named(world, "hotstrings.terminator_states.retired", "no built-in or custom delimiter has this key")
			assert_named(world, "hotstrings.terminator_states.space", "the value is not a boolean")
			assert_named(world, "hotstrings.terminator_consume.retired", "no built-in delimiter has this key")
			assert_named(world, "hotstrings.terminator_consume.period", "the value is not a boolean")
		end)
	end)

	helpers.it("names a scalar where the hotstring settings belong", function()
		World.run(nil, function(world)
			marked_by(world, { hotstrings = 5 })
			World.assert_holds(world.said(), "'hotstrings' ignored")
		end)
	end)

	helpers.it("refuses a configuration that was never decoded", function()
		World.run(nil, function(world)
			helpers.assert_eq(world.settings.adopt_configuration("text"), false)
			World.assert_holds(world.said(), "error hotstrings.terminator_settings Candidate word-delimiter settings "
				.. "were refused: ")
			World.assert_holds(world.said(), "word-delimiter settings need a decoded configuration")
		end)
	end)
end)

helpers.describe("word-delimiter settings: leaves imported from an older store", function()
	helpers.it("emits the custom list first, flagged, and only the states off their default", function()
		World.run(nil, function(world)
			local leaves = world.settings.leaves({ slash = true, space = true, ["custom_¤"] = false }, { USABLE },
				function() error("nothing is unusable here") end)
			helpers.assert_eq(leaves, {
				{ path = { "hotstrings", "terminators" }, value = { USABLE }, custom = true },
				{ path = { "hotstrings", "terminator_states", "custom_¤" }, value = false, custom = true },
				{ path = { "hotstrings", "terminator_states", "slash" }, value = true, custom = false },
			})
			local quiet = world.settings.leaves({ ["custom_¤"] = true }, { USABLE }, function() end)
			helpers.assert_eq(#quiet, 1, "an added delimiter is on by default")
		end)
	end)

	for position, case in ipairs({ { "states", { "text", {}, print } }, { "records", { {}, "text", print } },
		{ "a reject port", { {}, {}, "text" } } }) do
		helpers.it("refuses a call without " .. case[1] .. " (argument " .. position .. ")", function()
			World.run(nil, function(world)
				local ok, problem = pcall(world.settings.leaves, case[2][1], case[2][2], case[2][3])
				helpers.assert_eq(ok, false)
				World.assert_holds(tostring(problem),
					"word-delimiter leaves need states, custom records and a reject port")
			end)
		end)
	end
end)
