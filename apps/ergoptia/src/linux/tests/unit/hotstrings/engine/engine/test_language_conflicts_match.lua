--- tests/unit/hotstrings/engine/engine/test_language_conflicts_match.lua

--- ==============================================================================
--- MODULE: « Je tape aussi en » — Unit Tests (shared engine, Linux)
--- DESCRIPTION:
--- Replays the `match` cases of language_conflicts_vectors.json through the
--- real shared engine (a tagged entry is out when its language is typed, kept
--- otherwise, and a lower entry takes over), then the per-application switch
--- through the daemon's owner (language_settings.follow_focus, no reload), the
--- preview candidates, and a disabled entry dropped by the catalogue loader's
--- filter. Windows and macOS replay the same `match` cases.
--- ==============================================================================

local helpers = require("tests.helpers")

local Engine = require("hotstrings.engine.matcher")
local Conflicts = require("hotstrings.engine.language_conflicts")
local LanguageSettings = require("hotstrings.engine.catalogue.language_settings")
local Manifest = require("menu.engine.manifest_reader")

local function load_vectors()
	local path = helpers.driver_root() .. "/../_shared/tests/corpus/hotstrings/language_conflicts_vectors.json"
	local file = assert(io.open(path, "rb"))
	local raw = file:read("*a")
	file:close()
	return assert(require("core.text.engine.json").decode(raw))
end

local VECTORS = load_vectors()

--- A fresh engine holding the vector's rules.
local function engine_of(rules)
	local mappings = {}
	for _, rule in ipairs(rules) do
		mappings[#mappings + 1] = {
			trigger = rule.trigger, replacement = rule.output,
			is_word = rule.word ~= false, auto_expand = false, final_result = false,
			conflicts = rule.conflicts,
		}
	end
	local engine = Engine.new()
	engine:load_mappings(mappings)
	return engine
end

--- Types `typed` then a space; returns the screen.
local function replay(engine, typed)
	local screen = {}
	for ch in (typed .. " "):gmatch(".") do
		screen[#screen + 1] = ch
		local result = engine:on_char(ch, { is_terminator = ch == " ", cascade_max_arrows = 1 })
		if result then
			for _ = 1, result.backspace_count do table.remove(screen) end
			screen[#screen + 1] = result.replacement
			if result.replay_terminator then screen[#screen + 1] = result.replay_terminator end
			engine:reset()
		end
	end
	return table.concat(screen)
end

helpers.describe("shared engine: typed languages block tagged entries", function()
	for _, case in ipairs(VECTORS.match) do
		helpers.it("(language-conflicts-match) " .. case.name, function()
			require("hotstrings.engine.matcher.app_gate").set_blocked_languages(Conflicts.blocked_set(case.languages))
			local ok, screen = pcall(replay, engine_of(case.rules), case.typed)
			require("hotstrings.engine.matcher.app_gate").set_blocked_languages(nil)
			assert(ok, screen)
			helpers.assert_eq(screen, case.expect)
		end)
	end

	helpers.it("(language-conflicts-per-app) the application in front switches the list without a reload", function()
		local settings = Conflicts.resolve({ hotstrings = {
			typed_languages = {}, typed_languages_apps = { ["thunderbird"] = { "en" } },
		} }, Manifest.default_for)
		LanguageSettings._adopt_for_tests(settings)
		local rules = { { trigger = "diner", output = "dîner", conflicts = { "en" } } }
		local ok, err = pcall(function()
			LanguageSettings.follow_focus("Thunderbird")
			helpers.assert_eq(replay(engine_of(rules), "diner"), "diner ", "English is typed in Thunderbird")
			LanguageSettings.follow_focus("org.gnome.TextEditor")
			helpers.assert_eq(replay(engine_of(rules), "diner"), "dîner ", "other applications follow the empty global list")
		end)
		LanguageSettings._reset_for_tests()
		assert(ok, err)
	end)

	helpers.it("(language-conflicts-preview) a blocked entry is not offered in the preview", function()
		local engine = engine_of({ { trigger = "diner", output = "dîner", conflicts = { "en" } } })
		for ch in ("diner"):gmatch(".") do engine:on_char(ch, { is_terminator = false }) end
		require("hotstrings.engine.matcher.app_gate").set_blocked_languages({ en = true })
		local blocked_ok, blocked = pcall(engine.candidates, engine)
		require("hotstrings.engine.matcher.app_gate").set_blocked_languages(nil)
		local open = engine:candidates()
		assert(blocked_ok, blocked)
		helpers.assert_eq(#blocked, 0, "nothing offered while English is typed")
		helpers.assert_eq(#open > 0, true, "offered otherwise")
	end)

	helpers.it("(language-conflicts-disabled) a disabled entry is matched by its group, section and written trigger", function()
		local settings = Conflicts.resolve({ hotstrings = {
			disabled_entries = { "french_autocorrection/accents/diner" },
		} }, Manifest.default_for)
		LanguageSettings._adopt_for_tests(settings)
		local disabled = LanguageSettings.is_disabled("french_autocorrection", "accents", "diner")
		local other = LanguageSettings.is_disabled("french_autocorrection", "accents", "cote")
		LanguageSettings._reset_for_tests()
		helpers.assert_eq(disabled, true)
		helpers.assert_eq(other, false)
	end)

	helpers.it("(language-conflicts-last-entry) the last bundled correction is noted from the engine's result", function()
		local function fire(mapping)
			local engine = Engine.new()
			engine:load_mappings({ mapping })
			local result
			for ch in ("bete "):gmatch(".") do
				result = engine:on_char(ch, { is_terminator = ch == " ", cascade_max_arrows = 1 }) or result
			end
			return result
		end
		local bundled = { trigger = "bete", replacement = "bête", is_word = true, auto_expand = false,
			final_result = false, group = "french_autocorrection", section = "accents", source_trigger = "bete" }
		-- A personal result as the engine reports one: its source id set.
		local personal = { group = "personal", section = "mine", source_trigger = "bete", personal_source_id = "personal" }
		local ok, err = pcall(function()
			LanguageSettings.note_fired(personal)
			helpers.assert_eq(LanguageSettings.last_entry(), nil, "a personal entry is never offered")
			LanguageSettings.note_fired(fire(bundled))
			helpers.assert_eq(LanguageSettings.last_entry().key, "french_autocorrection/accents/bete",
				"the result carries the written trigger, group and section")
		end)
		LanguageSettings._reset_for_tests()
		assert(ok, err)
	end)
end)
