--- tests/unit/hotstrings/engine/common/personal/test_metadata_controls.lua

--- The delay, colour, preview and priority of a personal file or section: what
--- is admitted, what is greyed out and what an edit writes.
local helpers = require("tests.helpers")
local Metadata = require("hotstrings.engine.catalogue.personal_metadata")
local Codec = require("core.text.engine.toml_codec")

local SOURCE = '[_meta]\nsections_order = ["words"]\n[[words]]\n"a" = { output = "b" }\n'
local NONE = { delay = false, color = false, show_tooltip = false, priority = false }

local function with(overrides)
	local value = {}
	for key, field in pairs(NONE) do value[key] = field end
	for key, field in pairs(overrides) do value[key] = field end
	return value
end

helpers.describe("common personal metadata: values", function()
	helpers.it("admits each control inside its bounds only", function()
		for _, case in ipairs({ { "delay", 0 }, { "delay", 2.5 }, { "priority", 0 }, { "priority", 100 },
			{ "show_tooltip", false }, { "color", "#fff" } }) do
			helpers.assert_eq(Metadata.valid(case[1], case[2]), true, case[1] .. tostring(case[2]))
		end
		for _, case in ipairs({ { "delay", -1 }, { "delay", math.huge }, { "delay", 0 / 0 }, { "delay", "1" },
			{ "priority", -1 }, { "priority", 101 }, { "priority", 1.5 }, { "priority", "1" },
			{ "show_tooltip", "true" }, { "color", "red" }, { "other", 1 }, { "other" } }) do
			helpers.assert_eq(Metadata.valid(case[1], case[2]), false, case[1] .. tostring(case[2]))
		end
		helpers.assert_eq(Metadata.valid("delay", nil), true)
	end)

	helpers.it("greys out a control the source stores invalidly", function()
		helpers.assert_eq(Metadata.readonly_fields(SOURCE), NONE)
		helpers.assert_eq(Metadata.readonly_fields(SOURCE, "words"), NONE)
		local bad = SOURCE:gsub('%["words"%]\n', '["words"]\ndelay = "x"\npriority = 101\n')
		helpers.assert_eq(Metadata.readonly_fields(bad), with({ delay = true, priority = true }))
		helpers.assert_eq(Metadata.readonly_fields(SOURCE, "words", { delay = "x" }),
			with({ delay = true }))
		helpers.assert_eq(Metadata.readonly_fields(SOURCE, "words", { sections = { words = { color = "red" } } }),
			with({ color = true }))
		helpers.assert_eq(Metadata.readonly_fields("[[words\nbroken"),
			{ delay = true, color = true, show_tooltip = true, priority = true })
		helpers.assert_eq(Metadata.readonly_fields(SOURCE .. "[_META]\ndelay = 1\n").delay, true)
	end)

	helpers.it("refuses a row whose owner differs only by case", function()
		local rows = { { section = "_meta", key = "delay", value = 1 } }
		helpers.assert_eq(Metadata.exact_rows_available(SOURCE, rows), true)
		helpers.assert_eq(Metadata.exact_rows_available("[_meta]\ndelay = 1\n", rows), true)
		helpers.assert_eq(Metadata.exact_rows_available("[_Meta]\n", rows), false)
		helpers.assert_eq(Metadata.exact_rows_available("[_meta]\nDelay = 1\n", rows), false)
		helpers.assert_eq(Metadata.exact_rows_available("[_Meta]\ndelay = 1\n", rows), false)
		helpers.assert_eq(Metadata.exact_rows_available([[a = """]], {}), false, "an unscannable source")
		helpers.assert_eq(Metadata.exact_rows_available(SOURCE, {}), true)
		helpers.assert_eq(Metadata.exact_rows_available(1, rows), false)
		helpers.assert_eq(Metadata.exact_rows_available(SOURCE, 1), false)
	end)
end)

helpers.describe("common personal metadata: edits", function()
	local function decoded(plan) return Codec.decode(plan.content)._meta end

	helpers.it("writes and clears a file or section control", function()
		local file = Metadata.prepare(SOURCE, nil, "delay", 2)
		helpers.assert_eq({ decoded(file).delay, file.remove_file, file.remove_section }, { 2, false, false })
		helpers.assert_nil(decoded(Metadata.prepare(file.content, nil, "delay", nil)).delay)
		local section = Metadata.prepare(SOURCE, "words", "priority", 4)
		helpers.assert_eq({ decoded(section).sections.words.priority, section.remove_file, section.remove_section },
			{ 4, false, false })
		helpers.assert_eq(Metadata.prepare(SOURCE, nil, "delay", 2, { delay = 1 }).remove_file, true)
	end)

	helpers.it("moves a masking legacy file value into the file before a section edit", function()
		local legacy = { delay = 3, sections = { words = { delay = 1 } } }
		local plan = Metadata.prepare(SOURCE, "words", "delay", 2, legacy)
		helpers.assert_eq({ decoded(plan).delay, decoded(plan).sections.words.delay, plan.remove_file,
			plan.remove_section }, { 3, 2, true, true })
		local cleared = Metadata.prepare(SOURCE, "words", "delay", nil, legacy)
		helpers.assert_eq({ decoded(cleared).delay, cleared.remove_file, cleared.remove_section }, { nil, false, true })
	end)

	helpers.it("removes the old delay spelling of that section only", function()
		local old = SOURCE .. "[_meta.section_delays]\nwords = 1\nother = 2\n"
		local delays = decoded(Metadata.prepare(old, "words", "delay", 5)).section_delays
		helpers.assert_eq(delays, { other = 2 })
		helpers.assert_eq(decoded(Metadata.prepare(old, "words", "priority", 5)).section_delays.words, 1)
	end)

	helpers.it("refuses an edit it cannot own", function()
		for _, args in ipairs({ { 1, nil, "delay", 1 }, { SOURCE, nil, "delay", -1 }, { SOURCE, "", "delay", 1 },
			{ SOURCE, 1, "delay", 1 }, { "[[words\nbroken", nil, "delay", 1 }, { SOURCE, "none", "delay", 1 },
			{ SOURCE, "words", "delay", 1, { delay = -1 } } }) do
			helpers.assert_nil((Metadata.prepare(args[1], args[2], args[3], args[4], args[5])))
		end
		helpers.assert_eq({ Metadata.prepare(SOURCE .. "[_META]\n", nil, "delay", 1) },
			{ nil, "ambiguous-metadata-owner" })
		local bad = SOURCE:gsub('%["words"%]\n', '["words"]\ndelay = "x"\n')
		helpers.assert_eq({ Metadata.prepare(bad, nil, "delay", 1) }, { nil, "unavailable-metadata-owner" })
	end)
end)
