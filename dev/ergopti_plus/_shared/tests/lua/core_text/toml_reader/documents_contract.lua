--- _shared/tests/lua/core_text/toml_reader/documents_contract.lua

--- ==============================================================================
--- MODULE: TOML Reader Documents Contract
--- DESCRIPTION:
--- Fixes what the shared hotstring reader makes of a whole document: metadata,
--- headers, the lines a value spans and the order of sections and entries.
--- ==============================================================================

local M = {}

local Fixtures = require("tests.lua.core_text.toml_reader.fixtures")

local BOM = "\239\187\191"
local ENTRY = '"a" = { output = "b" }\n'

--- Counts the entries of each section by name.
--- @param document table
--- @return table counts
local function entry_counts(document)
	local counts = {}
	for name, section in pairs(document.sections) do counts[name] = #section.entries end
	return counts
end

--- Pins what the metadata blocks give.
--- @param helpers table The driver's test helpers.
local function register_metadata(helpers)
	local accepted, assert_refused = Fixtures.verdicts(helpers)

	helpers.describe("TOML reader documents", function()
		helpers.it("(toml-reader-documents) reads file metadata of the declared types only", function()
			local document = accepted(table.concat({
				"[_meta]", 'description = "About"', "delay = 0.5", 'color = "#fff"', "show_tooltip = false",
				"priority = 7", 'glyph = "★"', 'glyph_name_key = "star"', 'unknown = "x"',
			}, "\n") .. "\n")
			helpers.assert_eq(document.meta, {
				description = "About", delay = 0.5, color = "#fff", show_tooltip = false, priority = 7,
				glyph = "★", glyph_name_key = "star", sections = {}, sections_order = {}, section_delays = {},
			})
			helpers.assert_eq(accepted('[_meta]\ndescription = { en = "About", fr = "Sur" }\n').meta.description,
				{ en = "About", fr = "Sur" }, "a description may be one text per language")
			local wrong = accepted('[_meta]\ndescription = 5\ndelay = "5"\ncolor = 5\nshow_tooltip = "x"\npriority = "7"\nglyph = 5\nglyph_name_key = 6\n')
			local expected = Fixtures.empty_document().meta
			-- The glyph owner refuses a wrong glyph itself and logs it, so it is carried.
			expected.glyph, expected.glyph_name_key = 5, 6
			helpers.assert_eq(wrong.meta, expected, "a field of the wrong type is ignored")
		end)

		helpers.it("(toml-reader-documents) reads one section's metadata in either form", function()
			local document = accepted(table.concat({
				"[_meta.sections]", 'one = "First"', 'two = { en = "Second" }', '"with space" = "Third"', 'tight="Fourth"', 'with-dash = "Dash"', 'long = """Fi"fth"""',
				'= "x"', '"" = "x"',
				"number = 5", "broken = { x }", "junk",
				"[_meta.sections.one]", "delay = 0.25", 'color = "red"', "show_tooltip = true", "priority = 3", 'glyph = "x"', "junk",
				'[_meta.sections."a.b"] # note', 'description = """', 'Quoted"""',
				"[_meta.sections.bare]",
				"[_meta.sections.wrong]", "description = 5", 'delay = "x"', "color = 5", 'show_tooltip = "x"', 'priority = "x"',
				"[_meta.sections.map]", 'description = { fr = "Carte" }',
				"[_meta.section_delays]", "one = 0.5", "with-dash = 3", '"with space" = 2', 'two = "x"', "junk",
			}, "\n") .. "\n")
			helpers.assert_eq(document.meta, {
				description = "", sections_order = {}, section_delays = { one = 0.5, ["with-dash"] = 3, ["with space"] = 2 },
				sections = {
					one = { description = "First", delay = 0.25, color = "red", show_tooltip = true, priority = 3 },
					two = { description = { en = "Second" } },
					["with space"] = { description = "Third" }, tight = { description = "Fourth" }, ["with-dash"] = { description = "Dash" }, long = { description = 'Fi"fth' },
					["a.b"] = { description = "Quoted" },
					bare = { description = "" }, wrong = { description = "" }, map = { description = { fr = "Carte" } },
				},
			})
			helpers.assert_eq(document.sections, {}, "metadata alone creates no section")
			helpers.assert_eq(document.sections_order, {})
		end)

		helpers.it("(toml-reader-documents) refuses a damaged value in every kind of metadata", function()
			for _, header in ipairs({ "[_meta]", "[_meta.sections]", "[_meta.sections.one]", "[_meta.section_delays]" }) do
				for _, line in ipairs({ 'description = "x\\q"', '"x\\q" = "y"', 'description = { a = "x", a = "y" }', '"x" 5' }) do
					assert_refused(header .. "\n" .. line .. "\n[[one]]\n" .. ENTRY)
				end
			end
			assert_refused('[_meta]\nsections_order = ["one\\q"]\n[[one]]\n' .. ENTRY)
		end)
	end)
end

--- Pins which header opens which section.
--- @param helpers table The driver's test helpers.
local function register_headers(helpers)
	local accepted, assert_refused = Fixtures.verdicts(helpers)

	helpers.describe("TOML reader documents", function()
		helpers.it("(toml-reader-documents) describes a section whichever comes first", function()
			local meta = '[_meta.sections]\none = "First"\n'
			local table_meta = '[_meta.sections.one]\ndescription = "First"\n'
			for _, text in ipairs({
				meta .. "[[one]]\n" .. ENTRY, "[[one]]\n" .. ENTRY .. meta,
				table_meta .. "[[one]]\n" .. ENTRY, "[[one]]\n" .. ENTRY .. table_meta,
				"[one]\n" .. ENTRY .. meta, "[one]\n" .. ENTRY .. table_meta,
				meta .. "[one]\n" .. ENTRY, table_meta .. "[one]\n" .. ENTRY,
			}) do
				local document = accepted(text)
				helpers.assert_eq(document.sections.one.description, "First", text)
				helpers.assert_eq(#document.sections.one.entries, 1, text)
			end
			helpers.assert_eq(accepted(meta .. "[[two]]\n").sections, { two = { description = "", entries = {} } },
				"a section without metadata has an empty description")
		end)

		helpers.it("(toml-reader-documents) recognizes each header and gives other tables no owner", function()
			for _, case in ipairs({
				{ "[[one]]", "one" }, { "[one]", "one" }, { "  [[one]]\t# [note]", "one" }, { "[one]# note", "one" },
				{ "[one-two_3]", "one-two_3" }, { "[[a.b]]", "a.b" }, { "[[_meta.sections.x]]", "_meta.sections.x" },
				{ '[["a#b"]] # note', '"a#b"' }, { "[[]]", "" },
				-- Raw array names keep an unmatched quote; their comment is still a comment.
				{ "[[it's]] # note", "it's" }, { "[[it's]]# note", "it's" }, { "[[it's]]]\t# note", "it's]" },
				-- A complete identity is never shortened at a comment-looking part.
				{ "[[it's]] # b]]", "it's]] # b" },
				-- Text of a header is not the start of a value.
				{ "[[a='''b]]", "a='''b" },
			}) do
				local document = accepted(case[1] .. "\n" .. ENTRY, case[1])
				helpers.assert_eq(entry_counts(document), { [case[2]] = 1 }, case[1])
				helpers.assert_eq(document.sections_order, { case[2] }, case[1])
				helpers.assert_eq(document.meta.sections, {}, case[1])
			end
			for _, header in ipairs({ "[a.b]", "[_meta.other]", "[_meta.other.x]", "[other.sections.x]", "[_meta.sections.x.y]", '["quoted name"]' }) do
				local document = accepted("[[one]]\n" .. ENTRY .. header .. '\n"other" = { output = "c" }\ndescription = "x"\n')
				helpers.assert_eq(entry_counts(document), { one = 1 }, "lines under " .. header .. " belong to no section")
				helpers.assert_eq(document.meta, Fixtures.empty_document().meta, header)
			end
			helpers.assert_eq(accepted('"a" = { output = "b" }\nk = "x\\q"\n'), Fixtures.empty_document(), "lines above every header are ignored")
		end)

		helpers.it("(toml-reader-documents) refuses a partial or ambiguous header", function()
			for _, header in ipairs({
				"[one", "[[one", "[[one]", "[one] x", "[one]]", "[]", "[a..b]",
				"[[it's]] # b]] # c", "[[it's]] x", "[it's]] # c",
			}) do
				assert_refused(ENTRY .. "[[kept]]\n" .. ENTRY .. header .. "\n")
			end
		end)
	end)
end

--- Pins the lines a document is made of.
--- @param helpers table The driver's test helpers.
local function register_lines(helpers)
	local accepted, assert_refused = Fixtures.verdicts(helpers)

	helpers.describe("TOML reader documents", function()
		helpers.it("(toml-reader-documents) reads nothing inside a value that spans lines", function()
			for _, value in ipairs({
				'[\n[fake]\n"x" = { output = "y" },\n[[deep]]\n]', '{\n[fake]\n}', '"""\n[fake]\n"""', "'''\n[[fake]]\n'''",
				'[ """\n]\n[fake]\n""",\n[fake]\n]',
			}) do
				-- An unknown metadata field: only its extent matters here, not its value.
				local document = accepted("[_meta]\nunknown = " .. value .. "\npriority = 1\n[[two]]\n" .. ENTRY)
				helpers.assert_eq(entry_counts(document), { two = 1 }, "no section or entry comes from inside " .. value)
				helpers.assert_eq(document.meta.priority, 1, "the line after the value is read again: " .. value)
				-- The same value, cut before its end, is an incomplete file.
				assert_refused("[_meta]\nunknown = " .. value:match("^(.*)\n") .. "\n")
			end
			helpers.assert_eq(accepted("[one]\n# k = [\n\n \t\n  # '''\nafter = 1\n").sections.one,
				{ description = "", entries = {}, after = 1 }, "a comment opens no value")
		end)

		helpers.it("(toml-reader-documents) reads each of two values that span lines", function()
			local document = accepted('[_meta]\nsections_order = [\n"one"\n]\ndescription = """\nAbout"""\n\n# note\n[[one]]\n' .. ENTRY)
			helpers.assert_eq(document.meta.sections_order, { "one" })
			helpers.assert_eq(document.meta.description, "About", "the second value starts at its own line")
		end)

		helpers.it("(toml-reader-documents) drops one byte-order mark, at the start only", function()
			helpers.assert_eq(entry_counts(accepted(BOM .. "[[one]]\n" .. ENTRY)), { one = 1 })
			helpers.assert_eq(entry_counts(accepted("[[one]]\n" .. ENTRY .. BOM .. "[[two]]\n")), { one = 1 },
				"a later mark is data, so its line is no header")
		end)

		helpers.it("(toml-reader-documents) reads a last line without a newline, and refuses anything but text", function()
			helpers.assert_eq(entry_counts(accepted('[[one]]\n"a" = { output = "b" }')), { one = 1 })
			helpers.assert_eq(accepted(""), Fixtures.empty_document())
			for _, value in ipairs({ false, 5, {} }) do assert_refused(value) end
			assert_refused(nil)
		end)
	end)
end

--- Pins the order of the entries and sections.
--- @param helpers table The driver's test helpers.
local function register_order(helpers)
	local accepted, assert_refused = Fixtures.verdicts(helpers)

	helpers.describe("TOML reader documents", function()
		helpers.it("(toml-reader-documents) records every entry in file order across repeated sections", function()
			local document = accepted('[[b]]\n"1" = { output = "x" }\n[[a]]\n"2" = { output = "x" }\nk = 1\n[[b]]\n"3" = { output = "x" }\n[a]\n"4" = { output = "x" }\n')
			helpers.assert_eq(document.source_entries, {
				{ section = "b", index = 1 }, { section = "a", index = 1 }, { section = "b", index = 2 }, { section = "a", index = 2 },
			})
			helpers.assert_eq(document.sections_order, { "b", "a" }, "a repeated header names its section once")
			helpers.assert_eq(document.sections.b.entries[2].trigger, "3")
			helpers.assert_eq(document.sections.a.k, 1, "a repeated header keeps what the section held")
		end)

		helpers.it("(toml-reader-documents) orders sections as declared, then as written", function()
			local sections = "[[b]]\n[[a]]\n[c]\n"
			for _, case in ipairs({
				{ '["a"]', { "a" }, { "a", "b", "c" } },
				{ '["c", "-", "a", "-", "b"]', { "c", "-", "a", "-", "b" }, { "c", "-", "a", "-", "b" } },
				{ '[ "c" , "unknown","b" ] # note', { "c", "unknown", "b" }, { "c", "b", "a" } },
				{ "[]", {}, { "b", "a", "c" } },
				{ '["a", b, "c"]', { "a" }, { "a", "b", "c" } },
				-- One name per line, as an editor or a hand may write a long list.
				{ '[\n\t"c", # "b",\n\n\t# "a",\n\t"a"\n]', { "c", "a" }, { "c", "a", "b" } },
				{ '[ # note\r\n"c"\r\n] # note', { "c" }, { "c", "b", "a" } },
			}) do
				local document = accepted("[_meta]\nsections_order = " .. case[1] .. "\n" .. sections)
				helpers.assert_eq(document.meta.sections_order, case[2], "declared: " .. case[1])
				helpers.assert_eq(document.sections_order, case[3], "order from " .. case[1])
			end
			helpers.assert_eq(accepted('[_meta]\nsections_order=["c"]\n' .. sections).sections_order, { "c", "b", "a" })
			helpers.assert_eq(accepted(sections).sections_order, { "b", "a", "c" }, "no declaration keeps the file's order")
		end)

		helpers.it("(toml-reader-documents) reads the short forms of a section declared over several lines", function()
			local document = accepted('[_meta]\nsections_order = [\n\t"one",\n]\n[[one]]\n"q" = "t"\n')
			helpers.assert_eq(document.sections.one.entries[1].output, "t", "the declaration makes the line an entry")
			helpers.assert_nil(document.sections.one.q, "and not a plain value")
			assert_refused('[_meta]\nsections_order = [\n\t"one\\q",\n]\n[[one]]\n' .. ENTRY)
		end)

		helpers.it("(toml-reader-documents) gives a described section without a block an empty placeholder", function()
			local document = accepted('[_meta]\nsections_order = ["soon", "bare", "one"]\n[_meta.sections]\nsoon = "Later"\nunlisted = "No"\n[_meta.sections.bare]\n[[one]]\n')
			helpers.assert_eq(document.sections_order, { "soon", "bare", "one" })
			helpers.assert_eq(document.sections, {
				soon = { description = "Later", entries = {}, is_placeholder = true },
				bare = { description = "", entries = {}, is_placeholder = true },
				one = { description = "", entries = {} },
			})
		end)
	end)
end

--- Registers the contract cases.
--- @param helpers table The driver's test helpers.
function M.register(helpers)
	register_metadata(helpers)
	register_headers(helpers)
	register_lines(helpers)
	register_order(helpers)
end

return M
