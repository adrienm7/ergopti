--- _shared/tests/lua/core_text/toml_entry_reader_contract.lua

--- ==============================================================================
--- MODULE: TOML Entry Reader Contract
--- DESCRIPTION:
--- A hotstring catalogue is thousands of one-line entries, read on every Linux
--- boot and after every macOS update. These cases fix what one line means, the
--- odd and damaged forms included, and bound what reading it costs. Both drivers
--- replay them.
---
--- FEATURES & RATIONALE:
--- 1. Instructions, not a clock: the same figure on a busy host.
--- ==============================================================================

local M = {}

local ENTRIES = 1000
-- Every line used to go through the header grammar, and each member through six
-- whitespace calls: about 1,500 instructions an entry.
local INSTRUCTIONS_PER_ENTRY_MAX = 900
local PREAMBLE = '[_meta]\nsections_order = ["words"]\n[[words]]\n'

-- One line of a section, and what it gives: the trigger and output of its entry,
-- false when the line gives no entry, nil when the whole document is refused.
local LINES = {
	{ '"a" = { output = "b", is_word = true }', { "a", "b", is_word = true } },
	{ '"a"={output="b",is_word=true}', { "a", "b", is_word = true } },
	{ '\t"a"  =  {  is_word = true ,\toutput = "b"  }  # note', { "a", "b", is_word = true } },
	{ '"a" = { output = "b", }', { "a", "b" } },
	{ '"a" = { , output = "b" }', { "a", "b" } },
	{ '"a" = { output = "b" is_word = true }', { "a", "b", is_word = true } },
	{ '"a" = { output = "b", priority = 75 }', { "a", "b", priority = 75 } },
	{ '"a" = { output = "b", conflicts = ["de", "en"] }', { "a", "b", conflicts = 2 } },
	{ '"a" = { output = "}, x = {" }', { "a", "}, x = {" } },
	{ '"[_meta]" = { output = "x" }', { "[_meta]", "x" } },
	{ '"q\\"" = { output = "\\u00e9\\\\" }', { 'q"', "é\\" } },
	{ 'par = { output = "b" }', { "par", "b" } },
	{ '"a" = "b"', { "a", "b", is_word = true } },
	{ '"a" = { is_word = true }', false },
	{ '"a" = { output = "b", output = "c" }', nil },
	{ '"a" = { output = "b", output }', nil },
	{ '"a" = { output = "b }', nil },
	{ '"a" = { output = "b\\q" }', nil },
	{ '"a" { output = "b" }', nil },
}

--- Registers the contract cases.
--- @param helpers table The driver's test helpers.
function M.register(helpers)
	local Reader = require("core.text.engine.toml_codec.reader")
	local Instructions = require("tests.lua.core.instruction_count")

	helpers.describe("TOML entry reader", function()
		helpers.it("(toml-entry-reader) reads each form of an entry, and refuses the damaged ones", function()
			for _, case in ipairs(LINES) do
				local line, expected = case[1], case[2]
				local document, committed = Reader.parse_text(PREAMBLE .. line .. '\n"last" = { output = "kept" }\n')
				helpers.assert_eq(committed, expected ~= nil, line)
				if expected ~= nil then
					local entries = document.sections.words.entries
					helpers.assert_eq(entries[#entries].trigger, "last", "the next line after " .. line)
					helpers.assert_eq(#entries, expected and 2 or 1, line)
					if expected then
						local entry = entries[1]
						helpers.assert_eq(entry.trigger, expected[1], line)
						helpers.assert_eq(entry.output, expected[2], line)
						helpers.assert_eq(entry.is_word, expected.is_word == true, line)
						helpers.assert_eq(entry.priority, expected.priority, line)
						helpers.assert_eq(entry.conflicts and #entry.conflicts, expected.conflicts, line)
					end
				end
			end
		end)

		helpers.it("(toml-entry-reader) spends little on each entry of a catalogue", function()
			local lines = {}
			for index = 1, ENTRIES do
				lines[index] = '"trigger' .. index .. '★" = { output = "the text ' .. index
					.. '", is_word = true, auto_expand = true, is_case_sensitive = false, final_result = false }'
			end
			local source, document = PREAMBLE .. table.concat(lines, "\n"), nil
			local spent = Instructions.of(function() document = Reader.parse_text(source) end) / ENTRIES
			helpers.assert_eq(#document.sections.words.entries, ENTRIES)
			helpers.assert_true(spent > 0 and spent < INSTRUCTIONS_PER_ENTRY_MAX,
				string.format("one entry took %.0f instructions", spent))
		end)
	end)
end

return M
