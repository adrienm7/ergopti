--- tests/unit/ai/engine/prediction/selection/test_selection_translation_config.lua

--- ==============================================================================
--- MODULE: Selection Translation Configuration (macOS)
--- DESCRIPTION:
--- The shared files ai/engine/prediction/selection_translation.lua reads: a
--- broken install raises with the file and field at fault, each file is read
--- once until reset, and the binding choices follow the interface language.
--- ==============================================================================

local helpers = require("tests.helpers")
local Fixture = require("tests.support.ai.agt_translation_fixture")
local json = require("core.text.engine.json")

--- Returns translate.json with one field replaced.
local function config_with(field, value)
	local config = json.decode(Fixture.real(Fixture.FILES.config))
	config[field] = value
	return json.encode(config)
end

--- Asserts a call raises a message holding a fragment.
local function raises(fragment, fn, ...)
	local ok, err = pcall(fn, ...)
	helpers.assert_eq(ok, false, "expected an error holding " .. fragment)
	helpers.assert_true(tostring(err):find(fragment, 1, true) ~= nil, tostring(err))
end

helpers.describe("selection translation shared files", function()
	helpers.it("reads nothing when loaded and each file once until reset", function()
		Fixture.with(function(Translation, world)
			helpers.assert_eq(#world.file_reads, 0)
			Translation.config()
			Translation.locale_names()
			Translation.choices()
			Translation.choices()
			Translation.config()
			helpers.assert_eq(table.concat(world.file_reads, "|"),
				table.concat({ Fixture.FILES.config, Fixture.FILES.names, Fixture.FILES.order }, "|"))
			Translation.reset()
			Translation.choices()
			helpers.assert_eq(#world.file_reads, 6)
		end)
	end)

	helpers.it("raises for a missing or unreadable file, naming it", function()
		for key, path in pairs(Fixture.FILES) do
			Fixture.with(function(Translation, world)
				world.files[path] = false
				local reader = key == "config" and Translation.config
					or key == "names" and Translation.locale_names or Translation.choices
				raises("_shared/" .. path .. " is unreadable", reader)
			end)
		end
	end)

	helpers.it("raises for a file that is not JSON", function()
		Fixture.with(function(Translation, world)
			world.files[Fixture.FILES.config] = "{ broken"
			raises("_shared/ai/data/translate.json is not valid JSON: ", Translation.config)
		end)
	end)

	helpers.it("requires every text field of translate.json to be a non-empty string", function()
		for _, field in ipairs({ "ui_value", "tag", "user_prefix", "prompt", "prediction_prompt" }) do
			for _, bad in ipairs({ "", 4 }) do
				Fixture.with(function(Translation, world)
					world.files[Fixture.FILES.config] = config_with(field, bad)
					raises("field '" .. field .. "' must be a non-empty string", Translation.config)
				end)
			end
		end
	end)
end)

helpers.describe("selection translation limits, tables and choices", function()
	helpers.it("requires a positive token budget and a whole language byte limit", function()
		for _, bad in ipairs({ 0, -1, "800" }) do
			Fixture.with(function(Translation, world)
				world.files[Fixture.FILES.config] = config_with("max_tokens", bad)
				raises("'max_tokens' must be a positive number", Translation.config)
			end)
		end
		for _, bad in ipairs({ 0, 1.5, "256" }) do
			Fixture.with(function(Translation, world)
				world.files[Fixture.FILES.config] = config_with("max_language_bytes", bad)
				raises("no language byte limit", Translation.config)
			end)
		end
		for field, value in pairs({ max_tokens = 1, max_language_bytes = 1 }) do
			Fixture.with(function(Translation, world)
				world.files[Fixture.FILES.config] = config_with(field, value)
				helpers.assert_eq(Translation.config()[field], value)
			end)
		end
	end)

	helpers.it("requires the locale tables", function()
		Fixture.with(function(Translation, world)
			world.files[Fixture.FILES.names] = '{"locales":"fr"}'
			raises("locale_names.json holds no 'locales' table", Translation.locale_names)
			world.files[Fixture.FILES.names] = nil
			world.files[Fixture.FILES.order] = '{"order":"fr"}'
			raises("locale_order.json holds no 'order' list", Translation.choices)
		end)
	end)

	helpers.it("accepts a language binding within the byte limit only", function()
		Fixture.with(function(Translation)
			helpers.assert_eq(Translation.is_valid("en"), true)
			helpers.assert_eq(Translation.is_valid(""), false)
			helpers.assert_eq(Translation.is_valid(string.rep("a", 257)), false)
		end)
	end)

	helpers.it("offers the interface language first, under its native name", function()
		Fixture.with(function(Translation, world)
			local names = json.decode(Fixture.real(Fixture.FILES.names))
			local order = json.decode(Fixture.real(Fixture.FILES.order))
			local choices = Translation.choices()
			helpers.assert_eq(choices[1].value, "ui")
			helpers.assert_eq(choices[1].label, require("core.i18n.engine.i18n").format(
				"llm.translate.ui_language", names.locales.fr.name))
			helpers.assert_eq(#choices, #order.order + 1)
			helpers.assert_eq(choices[2].value, order.order[1])
			world.ui = "xx"
			raises("interface locale 'xx' has no native name", Translation.choices)
		end)
	end)
end)
