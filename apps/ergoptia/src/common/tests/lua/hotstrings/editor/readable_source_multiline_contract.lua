--- common/tests/lua/hotstrings/editor/readable_source_multiline_contract.lua

--- ==============================================================================
--- MODULE: A Hotstring Over Several Lines Beside a Damaged One (shared contract)
--- DESCRIPTION:
--- A user's file with one damaged line keeps every other hotstring, the ones
--- written over several lines included: their first line reads as nothing alone.
--- ==============================================================================

local Readable = require("hotstrings.engine.catalogue.readable_lines")

local HEAD = '[_meta]\nsections_order = ["a"]\n[[a]]\n'
local LAST = '"last" = { output = "z" }\n'

-- Each value and the number of lines it takes.
local VALUES = {
	{ '"long" = { output = """one\ntwo\nthree""" }\n', 3 },
	{ '"long" = { output = "y", alternatives = [\n"b",\n"c"\n] }\n', 4 },
	{ '"long" = {\noutput = "y"\n}\n', 3 },
}
local DAMAGED = { "k ] = 3\n", '"z" = "bad \\q"\n', "[[b]\n" }

--- @return table triggers What a document lists in its section, in file order.
local function triggers(document)
	local list = {}
	for index, entry in ipairs(document.sections.a.entries) do list[index] = entry.trigger end
	return list
end

--- @param helpers table The driver's test helpers (describe/it/assert_*).
return function(helpers)
	helpers.describe("damaged hotstring file: values over several lines (shared contract)", function()
		helpers.it("(damaged-line-multiline) keeps the hotstring written over several lines before the damaged one", function()
			for _, value in ipairs(VALUES) do
				for _, damaged in ipairs(DAMAGED) do
					local document, left_out, numbers = Readable.parse(HEAD .. value[1] .. damaged .. LAST)
					helpers.assert_eq(triggers(document), { "long", "last" }, value[1] .. damaged)
					helpers.assert_eq({ left_out, numbers }, { 1, { 4 + value[2] } }, "only the damaged line, by its number")
				end
			end
		end)

		helpers.it("(damaged-line-multiline) keeps the text of its lines", function()
			local document = Readable.parse(HEAD .. VALUES[1][1] .. DAMAGED[1])
			helpers.assert_eq(document.sections.a.entries[1].output, "one\ntwo\nthree")
		end)

		helpers.it("(damaged-line-multiline) looks for the end of a value over 200 lines, no further", function()
			for lines, kept in pairs({ [200] = { "long", "last" }, [201] = { "last" } }) do
				local value = '"long" = { output = "y", alternatives = [\n' .. ('"b",\n'):rep(lines - 2) .. "] }\n"
				helpers.assert_eq(triggers(Readable.parse(HEAD .. value .. DAMAGED[1] .. LAST)), kept, lines .. " lines")
			end
		end)
	end)
end
