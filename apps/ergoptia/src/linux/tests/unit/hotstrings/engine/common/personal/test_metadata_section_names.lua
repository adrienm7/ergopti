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
