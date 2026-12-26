--- tests/unit/hotstrings/engine/expander/expansion/test_language_conflicts_gate.lua

--- ==============================================================================
--- MODULE: « Je tape aussi en » — the would_fire gate (macOS)
--- DESCRIPTION:
--- would_fire is the one decision firing, the preview and the cascade share on
--- macOS (test_would_fire_single_source.lua). A mapping tagged `conflicts`
--- must be absent there while one of its languages is in force for the bundle
--- identifier in front, present otherwise, and the list must follow an
--- activation without a reload; no mapping fires at all in an application of
--- hotstrings.disabled_apps. Replays the `match` languages of
--- language_conflicts_vectors.json on a real expander mapping shape.
--- ==============================================================================

local helpers = require("tests.helpers")

local Expander = require("hotstrings.engine.expander.expander")
local LanguageFilter = require("hotstrings.engine.expander.language_filter")

--- A registry mapping of the exact match mode.
local function mapping(trigger, output, conflicts)
	return {
		trigger = trigger, match_mode = "exact", tlen = utf8.len(trigger),
		repl = output, plain_repl = output, is_word = false, conflicts = conflicts,
	}
end

helpers.describe("macOS hotstrings: typed languages gate would_fire", function()
	helpers.it("(language-conflicts-match) a tagged mapping is absent while its language is typed", function()
		local m = mapping("diner", "dîner", { "en" })
		LanguageFilter.publish({})
		helpers.assert_eq(Expander.would_fire(m, "diner"), "dîner", "no typed language: it fires")
		LanguageFilter.publish({ typed_languages = { "en" } })
		helpers.assert_eq(Expander.would_fire(m, "diner"), nil, "English typed: it is absent")
		helpers.assert_eq(Expander.would_fire(mapping("coeur", "cœur", { "de" }), "coeur"), "cœur",
			"a tag in another language still fires")
		helpers.assert_eq(Expander.would_fire(mapping("chaine", "chaîne"), "chaine"), "chaîne",
			"an untagged mapping is never absent")
		LanguageFilter.publish({})
	end)

	helpers.it("(language-conflicts-match) replays the shared match cases on the typed sentence", function()
		local file = assert(io.open(helpers.shared("tests/corpus/hotstrings/language_conflicts_vectors.json"), "rb"))
		local cases = require("core.text.engine.json").decode(file:read("*a")).match
		file:close()
		for _, case in ipairs(cases) do
			LanguageFilter.publish({ typed_languages = case.languages })
			local screen = case.typed
			for _, rule in ipairs(case.rules) do
				local plain = Expander.would_fire(mapping(rule.trigger, rule.output, rule.conflicts), case.typed)
				if plain then
					screen = case.typed:sub(1, #case.typed - #rule.trigger) .. plain
					break
				end
			end
			helpers.assert_eq(screen .. " ", case.expect, case.name)
		end
		LanguageFilter.publish({})
	end)

	helpers.it("(language-conflicts-per-app) the bundle identifier in front switches the list", function()
		local m = mapping("diner", "dîner", { "en" })
		LanguageFilter.publish({ typed_languages = {}, typed_languages_apps = { ["com.apple.mail"] = { "en" } } })
		LanguageFilter.set_front("com.apple.mail")
		helpers.assert_eq(Expander.would_fire(m, "diner"), nil, "English is typed in Mail")
		LanguageFilter.set_front("com.apple.TextEdit")
		helpers.assert_eq(Expander.would_fire(m, "diner"), "dîner", "other applications follow the global list")
		LanguageFilter.set_front(nil)
		LanguageFilter.publish({})
	end)

	helpers.it("(language-conflicts-disabled) a disabled entry is named by group, section and written trigger", function()
		LanguageFilter.publish({ disabled_entries = { "french_autocorrection/accents/diner" } })
		helpers.assert_eq(LanguageFilter.is_disabled("french_autocorrection", "accents", "diner"), true)
		helpers.assert_eq(LanguageFilter.is_disabled("french_autocorrection", "accents", "cote"), false)
		LanguageFilter.publish({})
	end)

	helpers.it("(hotstrings-disabled-apps) no mapping fires in an application without hotstrings", function()
		local m = mapping("chaine", "chaîne")
		LanguageFilter.publish({ disabled_apps = { "com.apple.Terminal" } })
		LanguageFilter.set_front("com.apple.Terminal")
		helpers.assert_eq(LanguageFilter.runs(true), false)
		helpers.assert_eq(Expander.would_fire(m, "chaine"), nil, "Terminal is listed: nothing fires")
		LanguageFilter.set_front("com.apple.terminal")
		helpers.assert_eq(Expander.would_fire(m, "chaine"), "chaîne", "a bundle identifier is exact on macOS")
		LanguageFilter.set_front("com.apple.TextEdit")
		helpers.assert_eq(Expander.would_fire(m, "chaine"), "chaîne", "other applications keep their hotstrings")
		LanguageFilter.set_front(nil)
		LanguageFilter.publish({})
		helpers.assert_eq(#LanguageFilter.disabled_apps(), 0)
	end)
end)
