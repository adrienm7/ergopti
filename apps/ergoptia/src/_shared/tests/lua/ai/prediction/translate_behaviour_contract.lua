--- _shared/tests/lua/ai/prediction/translate_behaviour_contract.lua

--- ==============================================================================
--- MODULE: Selection Translation Behaviour Contract
--- DESCRIPTION:
--- States what the shared translation logic promises to both Lua drivers: the
--- language values a binding admits, the language the prompt names, the answer
--- read back and the contextual profile. Expected values are literals.
--- ==============================================================================

local M = {}
local Translate = require("ai.engine.prediction.translate")

local NAMES = { locales = {
	de = { name = "Deutsch", flag = "DE" },
	ja = { name = "Nihongo", flag = "JA" },
	broken = "not an entry",
} }

--- Builds a decoded translate.json, then applies the overrides.
--- @param overrides table|nil Fields to replace.
--- @return table config
local function config_of(overrides)
	local config = {
		ui_value = "ui", tag = "TRANSLATION:", max_language_bytes = 16, user_prefix = "TEXT:\n",
		prompt = "To {language}. Already {language}?", prediction_prompt = "Into {language}; {language}.",
	}
	for key, value in pairs(overrides or {}) do config[key] = value end
	return config
end

--- Registers the admitted binding values.
--- @param helpers table Driver assertions and case registration.
local function run_binding(helpers)
	helpers.describe("Translation binding", function()
		helpers.it("admits language names and codes of any script", function()
			for _, value in ipairs({ "de", "ui", "x", "Scottish Gaelic", "Fran\195\167ais", "a~b",
				"\194\160a", "\227\129\130", "\240\144\128\128" }) do
				helpers.assert_eq(Translate.is_language_text(value), true, value)
			end
		end)

		helpers.it("refuses what would break the binding or the prompt", function()
			local cases = {
				{ "no value" }, { "a number", 5 }, { "empty", "" }, { "a leading space", " de" },
				{ "a trailing space", "de " }, { "the separator", "a|b" }, { "an opening brace", "a{b" },
				{ "a closing brace", "a}b" }, { "a null byte", "a\0b" }, { "a control byte", "a\31b" },
				{ "an inner newline", "a\nb" }, { "delete", "a\127b" }, { "invalid UTF-8", "a\255b" },
				{ "a truncated sequence", "a\195" }, { "the first C1 control", "a\194\128" },
				{ "the last C1 control", "a\194\159" },
			}
			for _, case in ipairs(cases) do
				helpers.assert_eq(Translate.is_language_text(case[2]), false, case[1])
			end
		end)

		helpers.it("bounds a value in bytes", function()
			local cases = {
				{ "at the limit", "abcd", 4, "abcd" }, { "one byte over", "abcde", 4, nil },
				{ "two bytes of one letter", "\195\169", 2, "\195\169" },
				{ "a letter over in bytes", "\195\169", 1, nil },
				{ "the smallest limit", "a", 1, "a" }, { "an inadmissible value", "a|b", 16, nil },
			}
			for _, case in ipairs(cases) do
				local config = config_of({ max_language_bytes = case[3] })
				helpers.assert_eq(Translate.parse(case[2], config, NAMES), case[4], case[1])
				helpers.assert_eq(Translate.is_valid(case[2], config, NAMES), case[4] ~= nil, case[1])
			end
		end)

		helpers.it("refuses a configuration without a whole positive byte limit", function()
			local cases = {
				{ "missing", false }, { "text", "16" }, { "a fraction", 1.5 }, { "zero", 0 }, { "negative", -3 },
			}
			for _, case in ipairs(cases) do
				local config = config_of({ max_language_bytes = case[2] })
				local ok, err = pcall(Translate.parse, "de", config, NAMES)
				helpers.assert_eq(ok, false, case[1])
				helpers.assert_contains(tostring(err), "translate: invalid language byte limit", case[1])
			end
		end)
	end)
end

--- Registers the language resolution and the menu choices.
--- @param helpers table Driver assertions and case registration.
local function run_languages(helpers)
	helpers.describe("Translation target language", function()
		helpers.it("follows the interface locale only for the interface value", function()
			helpers.assert_eq(Translate.target_locale("ui", config_of(), "ja"), "ja")
			helpers.assert_eq(Translate.target_locale("de", config_of(), "ja"), "de")
		end)

		helpers.it("names a shipped locale and no other", function()
			helpers.assert_eq(Translate.language_name("de", NAMES), "Deutsch")
			helpers.assert_eq(Translate.language_name("xx", NAMES), nil, "unknown code")
			helpers.assert_eq(Translate.language_name("broken", NAMES), nil, "malformed entry")
			helpers.assert_eq(Translate.language_name("len", { locales = "abc" }), nil, "malformed table")
			helpers.assert_eq(Translate.language_name("de", {}), nil, "no table")
		end)

		helpers.it("resolves a binding to the name the prompt uses", function()
			local cases = {
				{ "a shipped code", "de", "ja", "Deutsch" }, { "the interface language", "ui", "ja", "Nihongo" },
				{ "a free name", "Klingon", "ja", "Klingon" }, { "an unknown interface locale", "ui", "xx", nil },
				{ "an inadmissible value", "a|b", "ja", nil },
			}
			for _, case in ipairs(cases) do
				local language = Translate.resolve_language(case[2], config_of(), NAMES, case[3])
				helpers.assert_eq(language, case[4], case[1])
			end
		end)

		helpers.it("never resolves an inadmissible value, even without an interface value", function()
			local config = config_of()
			config.ui_value = nil
			helpers.assert_eq(Translate.resolve_language("a|b", config, NAMES, "de"), nil)
		end)

		helpers.it("offers the interface language first, then the locales in order", function()
			local choices = Translate.choices(NAMES, { order = { "ja", "de" } }, config_of(), "Mine")
			helpers.assert_eq(choices, {
				{ value = "ui", label = "Mine" },
				{ value = "ja", label = "JA Nihongo" },
				{ value = "de", label = "DE Deutsch" },
			})
		end)
	end)
end

--- Registers the request texts and the answer read back.
--- @param helpers table Driver assertions and case registration.
local function run_request(helpers)
	helpers.describe("Translation request and answer", function()
		helpers.it("builds the system and user turns", function()
			helpers.assert_eq(Translate.system_prompt(config_of(), "50% %1"), "To 50% %1. Already 50% %1?")
			helpers.assert_eq(Translate.user_text(config_of(), "a\nb"), "TEXT:\na\nb")
		end)

		helpers.it("reads what follows the tag", function()
			local cases = {
				{ "several lines, trimmed", "ok\nTRANSLATION:  one\ntwo \n", "one\ntwo" },
				{ "any case", "translation: x", "x" },
				{ "a bold tag loses its closing marker", "**TRANSLATION:** hi", "hi" },
				{ "a bold tag later in the block", "ok\n**TRANSLATION:**hi", "hi" },
				{ "Markdown survives a plain tag", "TRANSLATION:** hi", "** hi" },
				{ "a bold translation survives", "TRANSLATION: **hi**", "**hi**" },
				{ "a bold tag keeps other markers", "**TRANSLATION: a**", "a**" },
				{ "no tag", "hello", nil },
				{ "nothing after the tag", "TRANSLATION: \n", nil },
				{ "no block", nil, nil },
				{ "a block that is no string", 3, nil },
			}
			for _, case in ipairs(cases) do
				helpers.assert_eq(Translate.extract(config_of(), case[2]), case[3], case[1])
			end
		end)

		helpers.it("takes the tag as plain text", function()
			local config = config_of({ tag = "T.:" })
			helpers.assert_eq(Translate.extract(config, "TX: no T.: yes"), "yes")
		end)

		helpers.it("builds the contextual rewrite profile of the target", function()
			helpers.assert_eq(Translate.prediction_profile("ui", config_of(), NAMES, "de"), {
				id = "translate", label = "Deutsch", batch = false, system_single = "Into Deutsch; Deutsch.",
			})
			helpers.assert_eq(Translate.prediction_profile("ui", config_of(), NAMES, "xx"), nil)
		end)

		helpers.it("refuses a configuration without a contextual prompt", function()
			for _, prompt in ipairs({ false, "", 4 }) do
				local config = config_of({ prediction_prompt = prompt })
				local ok, err = pcall(Translate.prediction_profile, "de", config, NAMES, "de")
				helpers.assert_eq(ok, false, tostring(prompt))
				helpers.assert_contains(tostring(err), "translate: missing contextual prompt")
			end
		end)
	end)
end

--- Registers every case of the contract.
--- @param helpers table Driver assertions and case registration.
function M.run(helpers)
	run_binding(helpers)
	run_languages(helpers)
	run_request(helpers)
end

return M
