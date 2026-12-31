--- tests/unit/hotstrings/engine/common/language/test_language_packs.lua

--- The language packs of the catalogue index, their menu labels and what the
--- manifest ships for each bundled section.
local helpers = require("tests.helpers")
local Languages = require("hotstrings.engine.languages")

local function pack(overrides)
	local entry = { locale = "fr", categories_order = { "accents", "words" } }
	for key, value in pairs(overrides or {}) do entry[key] = value end
	return { languages = { order = { "french" }, french = entry } }
end

helpers.describe("common language packs: the index", function()
	helpers.it("reads the ordered packs and names their groups", function()
		local packs = Languages.packs(pack())
		helpers.assert_eq(packs, { { id = "french", locale = "fr", categories = { "accents", "words" } } })
		helpers.assert_eq(Languages.groups(packs), {
			french_accents = { language = "french", stem = "accents", locale = "fr" },
			french_words = { language = "french", stem = "words", locale = "fr" } })
		helpers.assert_eq(Languages.packs({}), {})
		helpers.assert_eq(Languages.groups(nil), {})
		helpers.assert_eq(Languages.group_id("a", "b"), "a_b")
	end)

	helpers.it("raises on a broken index", function()
		local broken = { "x", { languages = 3 }, { languages = {} }, { languages = { order = "french" } },
			{ languages = { order = { "french" } } }, pack({ locale = 1 }), pack({ locale = "" }),
			pack({ categories_order = "a" }), pack({ categories_order = {} }) }
		for index, value in ipairs(broken) do
			helpers.assert_contains(helpers.assert_throws(function() Languages.packs(value) end),
				"hotstrings.engine.languages", tostring(index))
		end
	end)

	helpers.it("labels a pack with its flag and native name", function()
		local rows = { { code = "en", flag = "E", name = "English" }, { code = "fr", flag = "F", name = "Français" },
			{ code = "a", flag = "", name = "A" }, { code = "b", name = "B" }, { code = "c", flag = "C" },
			{ code = "d", flag = "D", name = "" } }
		helpers.assert_eq(Languages.label("fr", rows), "F Français")
		helpers.assert_eq(Languages.name("fr", rows), "Français")
		for _, code in ipairs({ "a", "b", "c" }) do
			helpers.assert_contains(helpers.assert_throws(function() Languages.label(code, rows) end), "no flag")
		end
		for _, code in ipairs({ "c", "d" }) do
			helpers.assert_contains(helpers.assert_throws(function() Languages.name(code, rows) end), "has no name")
		end
		helpers.assert_contains(helpers.assert_throws(function() Languages.label("zz", rows) end), "unknown locale")
		helpers.assert_contains(helpers.assert_throws(function() Languages.name("zz", rows) end), "no language")
		local variants = require("_generated.locale_variants")
		helpers.assert_eq(Languages.label("fr-CA", rows, variants), "🇨🇦 Français (Canada)")
		helpers.assert_eq(Languages.name("fr-CA", rows, variants), "Français (Canada)")
		helpers.assert_eq(Languages.name("fr", rows, variants), "Français", "the language keeps its name beside its variant")
		helpers.assert_contains(helpers.assert_throws(function() Languages.label("fr-CA", rows) end), "unknown locale")
		helpers.assert_throws(function() Languages.label("fr") end)
		helpers.assert_throws(function() Languages.name("fr") end)
	end)
end)

helpers.describe("common language packs: bundled section defaults", function()
	local function row(section, id, default)
		return { section = section, id = id, default = default, path = section .. "." .. id }
	end
	local features = {
		row("other.auto_fix", "s", { enabled = true, time_activation_seconds = 9 }),
		{ id = "s", default = { enabled = true } },
		row("hotstrings.auto_fix", "other", { enabled = true }),
		row("hotstrings.auto_fix", "s", false),
		row("hotstrings.auto_fix", "s", { enabled = false, time_activation_seconds = 0 }),
		row("hotstrings.personal", "p", { enabled = true, time_activation_seconds = 2 }),
		row("hotstrings.plain", "s", { enabled = "yes" }),
		row("hotstrings.bad", "negative", { time_activation_seconds = -1 }),
		row("hotstrings.bad", "infinite", { time_activation_seconds = math.huge }),
		row("hotstrings.bad", "nan", { time_activation_seconds = 0 / 0 }),
		row("hotstrings.bad", "text", { time_activation_seconds = "1" }),
	}

	helpers.it("finds the row of a group under either spelling", function()
		helpers.assert_eq(Languages.section_feature(features, "autofix", "s"), features[5])
		helpers.assert_eq(Languages.section_default(features, "auto_fix", "s"), false)
		helpers.assert_eq(Languages.section_default(features, "personal", "p"), true)
		helpers.assert_nil(Languages.section_default(features, "plain", "s"))
		helpers.assert_nil(Languages.section_default(features, "auto_fix", "none"))
		helpers.assert_nil(Languages.section_feature(nil, "auto_fix", "s"))
	end)

	helpers.it("answers the declared delay of a built-in section only", function()
		helpers.assert_eq(Languages.section_default_delay(features, "auto_fix", "s"), 0)
		for _, case in ipairs({ { "personal", "p" }, { "per_sonal", "p" }, { "auto_fix", "other" },
			{ "auto_fix", "none" }, { "auto_fix", "" }, { "auto_fix" }, { nil, "s" }, { 3, "s" } }) do
			helpers.assert_nil(Languages.section_default_delay(features, case[1], case[2]))
		end
		for _, section in ipairs({ "negative", "infinite", "nan", "text" }) do
			helpers.assert_contains(helpers.assert_throws(function()
				Languages.section_default_delay(features, "bad", section)
			end), "bad." .. section)
		end
	end)

	helpers.it("persists a choice only for a named, real section", function()
		helpers.assert_eq(Languages.section_actionable({ name = "a" }), true)
		for _, section in ipairs({ { name = "-" }, { name = 1 }, { name = "a", is_module_placeholder = true }, {} }) do
			helpers.assert_eq(Languages.section_actionable(section), false)
		end
		helpers.assert_eq(Languages.section_actionable("a"), false)
	end)
end)
