--- _shared/tests/lua/core_text/toml_reader/crossing_lines_contract.lua

--- ==============================================================================
--- MODULE: TOML Reader Crossing Lines Contract
--- DESCRIPTION:
--- Values whose quotes and brackets close out of order. Such a file is not valid
--- TOML, and both drivers have always read it in one precise way: a text left
--- open refuses the file, a text that holds a bracket keeps it, and a member read
--- past a bracket that closed too early is kept.
--- ==============================================================================

local M = {}

local HOTSTRINGS = '[_meta]\nsections_order = ["words"]\n[[words]]\n'

function M.register(helpers)
	local Reader = require("core.text.engine.toml_codec.reader")

	--- The first entry of the section and whether the file was accepted.
	local function first_entry(line)
		local document, accepted = Reader.parse_text(HOTSTRINGS .. line .. "\n")
		local section = document.sections.words
		return section and section.entries[1] or {}, accepted
	end

	helpers.describe("toml_reader values that close out of order", function()
		helpers.it("refuses a list of sections whose last text is left open", function()
			local document, accepted = Reader.parse_text("[_meta]\nsections_order = [ '\n] '\"\n[[words]]\n")
			helpers.assert_eq(accepted, false)
			helpers.assert_eq(document.sections, {})
		end)

		helpers.it("keeps the brackets a language text holds across a line break", function()
			local entry, accepted = first_entry("\"t\" = { output = \"o\", conflicts = [ '\n]} ' ]")
			helpers.assert_eq(accepted, true)
			helpers.assert_eq({ entry.output, entry.conflicts }, { "o", { "\n]} " } })
		end)

		helpers.it("reads an entry as written when a bracket closes it too early", function()
			local entry, accepted = first_entry('"t" = { output = "o", priority = 7 ] # , is_word = true }')
			helpers.assert_eq(accepted, true)
			helpers.assert_eq({ entry.output, entry.is_word }, { "o", true })
		end)
	end)
end

return M
