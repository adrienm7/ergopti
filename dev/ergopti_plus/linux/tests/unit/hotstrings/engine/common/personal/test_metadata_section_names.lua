--- tests/unit/hotstrings/engine/common/personal/test_metadata_section_names.lua

--- ==============================================================================
--- MODULE: Settings Of A Section The Editor Named
--- DESCRIPTION:
--- The editor writes a section's name as « words = "Name" » under
--- [_meta.sections]; a setting of that section lives in the table of the same
--- name, and TOML cannot hold both. The name moves into the table.
--- ==============================================================================

local helpers = require("tests.helpers")
local Metadata = require("hotstrings.engine.catalogue.personal_metadata")
local Reader = require("core.text.engine.toml_codec.reader")
local Codec = require("core.text.engine.toml_codec")

local function file(name_line, extra)
	return table.concat({ "[_meta]", 'sections_order = ["words", "other"]', "", "[_meta.sections]", name_line,
		'other = "Other"', extra or "", "[[words]]", '"a" = { output = "b" }', "[[other]]",
		'"c" = { output = "d" }', "" }, "\n")
end

helpers.describe("personal metadata: a section the editor named", function()
	for _, written in ipairs({ 'words = "Mots"', '"words" = "Mots"', 'words = { en = "Words", fr = "Mots" }' }) do
		helpers.it("offers and saves its settings, keeping " .. written, function()
			local content = file(written)
			local unavailable = Metadata.readonly_fields(content, "words")
			for _, field in ipairs({ "delay", "color", "show_tooltip", "priority" }) do
				helpers.assert_eq(unavailable[field], false, field)
			end
			local plan = assert(Metadata.prepare(content, "words", "delay", 2))
			helpers.assert_not_nil(Codec.decode(plan.content), "the saved file is TOML")
			local parsed, committed = Reader.parse_text(plan.content)
			helpers.assert_eq(committed, true)
			helpers.assert_eq(parsed.meta.sections.words.delay, 2)
			local before = Reader.parse_text(content)
			helpers.assert_eq(helpers.inspect(parsed.meta.sections.words.description),
				helpers.inspect(before.meta.sections.words.description))
			helpers.assert_eq(parsed.meta.sections.other.description, "Other")
		end)
	end

	helpers.it("joins the names of a file that starts with a byte order mark", function()
		local mark = "\239\187\191"
		local content = mark .. '[_meta.sections]\nwords = "Mots"\n[_meta.sections.words]\ndelay = 1\n[[words]]\n"a" = { output = "b" }\n'
		helpers.assert_eq(Metadata.readonly_fields(content, "words").delay, false)
		local plan = assert(Metadata.prepare(content, "words", "delay", 2))
		helpers.assert_eq(plan.content:sub(1, 3), mark)
		helpers.assert_not_nil(Codec.decode(plan.content), "the saved file is TOML")
		local parsed = Reader.parse_text(plan.content)
		helpers.assert_eq(parsed.meta.sections.words.description, "Mots")
		helpers.assert_eq(parsed.meta.sections.words.delay, 2)
	end)

	helpers.it("keeps the name the section's table already has", function()
		local content = file('words = "Old"', '[_meta.sections.words]\ndescription = "Kept"\n')
		local plan = assert(Metadata.prepare(content, "words", "priority", 3))
		helpers.assert_not_nil(Codec.decode(plan.content))
		local parsed = Reader.parse_text(plan.content)
		helpers.assert_eq(parsed.meta.sections.words.description, "Kept")
		helpers.assert_eq(parsed.meta.sections.words.priority, 3)
	end)

	helpers.it("leaves the name alone when a setting is only cleared", function()
		local content = file('words = "Mots"')
		local plan = Metadata.prepare(content, "words", "delay", nil)
		helpers.assert_contains(plan and plan.content or content, 'words = "Mots"')
	end)
end)

helpers.describe("personal metadata: the table that receives the name", function()
	local EMPTY_TABLE = '[_meta.sections.words]'
	local BODY = '[[words]]\n"a" = { output = "b" }\n'

	local function saved(content, field, value)
		local plan = assert(Metadata.prepare(content, "words", field, value))
		helpers.assert_not_nil(Codec.decode(plan.content), "the saved file is TOML")
		return Reader.parse_text(plan.content), plan.content
	end

	helpers.it("names an empty table of the section, not what follows it", function()
		local content = '[_meta.sections]\nwords = "Mots"\n' .. EMPTY_TABLE .. "\n" .. BODY
		local parsed = saved(content, "priority", 3)
		helpers.assert_eq(parsed.meta.sections.words.description, "Mots")
		helpers.assert_eq(parsed.meta.sections.words.priority, 3)
	end)

	helpers.it("names a table written last, without a final newline", function()
		local content = BODY .. '[_meta.sections]\nwords = "Mots"\n' .. EMPTY_TABLE
		local parsed = saved(content, "priority", 3)
		helpers.assert_eq(parsed.meta.sections.words.description, "Mots")
		helpers.assert_eq(parsed.meta.sections.words.priority, 3)
	end)

	helpers.it("ends the name's line when it completes a last table being cleared", function()
		local content = BODY .. '[_meta.sections]\nwords = "Mots"\n' .. EMPTY_TABLE
		local _, written = saved(content, "delay", nil)
		helpers.assert_contains(written, 'description = "Mots"\n')
	end)

	helpers.it("clears a setting of a file that names the section twice", function()
		local content = file('words = "Old"', EMPTY_TABLE .. '\ndescription = "Kept"\ndelay = 2\n')
		local parsed = saved(content, "delay", nil)
		helpers.assert_eq(parsed.meta.sections.words.description, "Kept")
		helpers.assert_nil(parsed.meta.sections.words.delay)
	end)

	helpers.it("takes no description from a line above the first table", function()
		local parsed = saved('description = "Root"\n' .. file('words = "Mots"'), "delay", 2)
		helpers.assert_eq(parsed.meta.sections.words.description, "Mots")
	end)

	helpers.it("moves a name written between single quotes", function()
		local parsed = saved(file("'words' = \"Mots\""), "delay", 2)
		helpers.assert_eq(parsed.meta.sections.words.description, "Mots")
	end)

	helpers.it("refuses a file whose top already holds the section's key", function()
		local content = 'words = "Root"\n' .. file("")
		helpers.assert_nil((Metadata.prepare(content, "words", "delay", 2)))
	end)

	helpers.it("reads headers followed by a note and adds no second one", function()
		local content = '[_meta] # note\ndelay = 1\n\n[[words]] # note\n"a" = { output = "b" }\n'
		helpers.assert_eq(Reader.parse_text(content).sections_order[1], "words")
		local plan = assert(Metadata.prepare(content, nil, "delay", 2))
		local _, headers = plan.content:gsub("%[_meta%]", "")
		helpers.assert_eq(headers, 1)
		helpers.assert_eq(Reader.parse_text(plan.content).meta.delay, 2)
	end)

	helpers.it("offers no control for bytes it was not given", function()
		for field, unavailable in pairs(Metadata.readonly_fields(nil, "words")) do
			helpers.assert_eq(unavailable, true, field)
		end
	end)
end)
