--- _shared/tests/lua/core_text/toml_reader/entry_text_forms_contract.lua

--- ==============================================================================
--- MODULE: Hotstring Entry Text Forms Contract
--- DESCRIPTION:
--- Replays _shared/tests/corpus/hotstrings/entry_text_forms_vectors.json through
--- the hotstring file reader of macOS and Linux: a hand-written file gives the
--- same entries whichever of the four TOML forms its texts use, and a priority
--- that counts for nothing drops neither its entry nor the ones around it. The
--- Windows suite registers the same files.
---
--- ROOT CAUSE ENCODED:
--- The reader knew no literal text ('…' and '''…'''): such an entry was skipped
--- without a word. A priority past the integers was read as a rounded float and
--- won over every other hotstring.
--- ==============================================================================

--- @param helpers table Driver test helpers.
return function(helpers)
	local file = assert(io.open(
		require("core.fs.engine.paths").shared("tests/corpus/hotstrings/entry_text_forms_vectors.json"), "rb"))
	local corpus = assert(require("core.text.engine.json").decode(file:read("*a")))
	file:close()
	local Reader = require("core.text.engine.toml_codec.reader")

	--- The entries of a document in file order.
	local function entries_of(document)
		local found = {}
		for _, record in ipairs(document.source_entries) do
			found[#found + 1] = document.sections[record.section].entries[record.index]
		end
		return found
	end

	helpers.describe("shared hotstring entry text forms", function()
		helpers.it("(toml-entry-text-forms) the corpus holds its cases", function()
			helpers.assert_true(#corpus.cases >= 30, "got " .. #corpus.cases)
		end)
		for _, vector in ipairs(corpus.cases) do
			helpers.it("(toml-entry-text-forms) " .. vector.id, function()
				local document, committed = Reader.parse_text(vector.toml)
				helpers.assert_eq(committed, true, "the file is read")
				local found = entries_of(document)
				local triggers, wanted = {}, {}
				for _, entry in ipairs(found) do triggers[#triggers + 1] = entry.trigger end
				for _, entry in ipairs(vector.entries) do wanted[#wanted + 1] = entry.trigger end
				helpers.assert_eq(triggers, wanted, "the entries of the file")
				for index, entry in ipairs(vector.entries) do
					helpers.assert_eq(found[index].output, entry.output, entry.trigger .. " output")
					helpers.assert_eq(found[index].alternatives, entry.alternatives, entry.trigger .. " alternatives")
					local priority = type(entry.priority) == "number" and entry.priority or nil
					helpers.assert_eq(found[index].priority, priority, entry.trigger .. " priority")
				end
			end)
		end

		helpers.it("(toml-entry-text-forms) the metadata reads literal texts too", function()
			local document = Reader.parse_text(table.concat({
				"[_meta]", "description = 'My \\file'", "color = '#aabbcc'", "sections_order = ['b', '''a''']",
				"[_meta.sections]", "'a' = 'First'", "[_meta.sections.b]", "description = '''Second'''",
				"[[a]]", "'x' = 'y'", "[[b]]", "'x' = 'y'",
			}, "\n"))
			helpers.assert_eq(document.meta.description, "My \\file")
			helpers.assert_eq(document.meta.color, "#aabbcc")
			helpers.assert_eq(document.sections_order, { "b", "a" })
			helpers.assert_eq(document.sections.a.description, "First")
			helpers.assert_eq(document.sections.b.description, "Second")
		end)
		helpers.it("(toml-entry-text-forms) a file or section priority that counts for nothing is no priority", function()
			local document, committed = Reader.parse_text(table.concat({
				"[_meta]", "priority = 99999999999999999999", 'sections_order = ["a", "b"]',
				"[_meta.sections.a]", "priority = 101", "[_meta.sections.b]", "priority = 60",
				"[[a]]", '"x" = "y"', "[[b]]", '"x" = "y"',
			}, "\n"))
			helpers.assert_eq(committed, true)
			helpers.assert_eq(document.meta.priority, nil)
			helpers.assert_eq(document.meta.sections.a.priority, nil)
			helpers.assert_eq(document.meta.sections.b.priority, 60)
			helpers.assert_eq(#document.source_entries, 2)
		end)
		helpers.it("(toml-entry-text-forms) a literal text that never closes loses its own line only", function()
			local document, committed = Reader.parse_text(table.concat({
				"[_meta]", 'sections_order = ["s"]', "[[s]]",
				'"aa" = "kept"', "\"bad\" = 'open", "'bad = \"open\"", "'bad'", "\"bad2\" = 'x' y", '"last" = "end"',
			}, "\n"))
			helpers.assert_eq(committed, true)
			local found = entries_of(document)
			helpers.assert_eq({ #found, found[1].trigger, found[#found].trigger }, { 2, "aa", "last" })
		end)
	end)
end
