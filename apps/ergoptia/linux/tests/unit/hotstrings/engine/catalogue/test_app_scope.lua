--- tests/unit/hotstrings/engine/catalogue/test_app_scope.lua

--- ==============================================================================
--- MODULE: Applications With Personal Hotstrings Only (Linux)
--- DESCRIPTION:
--- The shared scope corpus, then hotstrings.personal_only_apps through its Linux
--- owner (language_settings.lua) and the engines it silences: the matcher and its
--- preview, which let a personal entry win behind a silenced pack one, and the
--- dynamic rules, whose dates stop and whose personal tags stay.
--- ==============================================================================

local helpers = require("tests.helpers")
local restore_family_preferences = require("tests.support.dynamic_hotstrings_fixture").install()
local Dynamic = helpers.load_module("hotstrings.engine.dynamic.manager")
local Engine = require("hotstrings.engine.matcher")
local LanguageSettings = require("hotstrings.engine.catalogue.language_settings")
local Conflicts = require("hotstrings.engine.language_conflicts")
local Manifest = require("menu.engine.manifest_reader")

local function shared_json(path)
	local file = assert(io.open(helpers.driver_root() .. "/../_shared/" .. path, "rb"))
	local raw = file:read("*a")
	file:close()
	return assert(require("core.text.engine.json").decode(raw))
end

require("tests.lua.hotstrings.app_scope_contract")(helpers, shared_json("tests/corpus/hotstrings/app_scope_vectors.json"))

--- Runs `body` with « code » listed as personal-only, then forgets the settings.
local function with_settings(lists, body)
	local settings = Conflicts.resolve({}, Manifest.default_for)
	settings.disabled_apps, settings.personal_only_apps = lists.disabled or {}, lists.personal_only or {}
	LanguageSettings._adopt_for_tests(settings)
	local ok, err = pcall(body)
	LanguageSettings._reset_for_tests()
	if not ok then error(err, 0) end
end

--- An engine where a shipped entry of higher priority hides a personal one.
local function engine_with_both()
	local engine = Engine.new()
	engine:load_mappings({
		{ trigger = "adr", replacement = "adresse", group = "rolls", priority = 90, is_word = true, auto_expand = true },
		{ trigger = "adr", replacement = "12 rue des Lilas", group = "personal", priority = 10, is_word = true, auto_expand = true },
	})
	return engine
end

local function typed(engine, text)
	local result
	for ch in text:gmatch(".") do result = engine:on_char(ch, { is_terminator = false, cascade_max_arrows = 1 }) end
	return result and result.replacement or nil
end

helpers.describe("applications with personal hotstrings only (Linux)", function()
	helpers.it("(hotstrings-personal-only-apps) a silenced pack entry leaves its place to a personal one", function()
		with_settings({ personal_only = { "code" } }, function()
			LanguageSettings.follow_focus("firefox")
			helpers.assert_eq(typed(engine_with_both(), "adr"), "adresse", "elsewhere the pack entry wins")
			LanguageSettings.follow_focus("Code")
			helpers.assert_true(LanguageSettings.personal_only())
			helpers.assert_eq(typed(engine_with_both(), "adr"), "12 rue des Lilas", "the personal entry fires")
			local preview = engine_with_both()
			typed(preview, "ad")
			for _, row in ipairs(preview:candidates(5)) do
				helpers.assert_eq(row.replacement, "12 rue des Lilas", "the bubble offers what would fire")
			end
			LanguageSettings.follow_focus("firefox")
			helpers.assert_eq(typed(engine_with_both(), "adr"), "adresse", "the focus switches it back")
		end)
	end)

	helpers.it("(hotstrings-personal-only-apps) the dates stop, the personal tags stay", function()
		local path = os.tmpname()
		local file = assert(io.open(path, "w"))
		file:write('[info]\nfirst_name = "Marie"\n\n[letters]\np = "first_name"\n')
		file:close()
		local ok, err = pcall(function()
			Dynamic.init({ trigger_char = "\\", personal_info_path = path })
			assert(Dynamic.set_enabled(true))
			with_settings({ personal_only = { "code" } }, function()
				LanguageSettings.follow_focus("firefox")
				helpers.assert_true(Dynamic.claims("dt\\", true), "a date rule fires elsewhere")
				LanguageSettings.follow_focus("code")
				helpers.assert_true(not Dynamic.claims("dt\\", true), "no date there")
				helpers.assert_eq(#Dynamic.preview_candidates("dt", true), 0, "and none offered")
				helpers.assert_true(Dynamic.claims("@p\\", true), "the user's own tag still fires")
				helpers.assert_true(Dynamic.is_rule_enabled(nil, "date"), "the menu's switch is not touched")
			end)
		end)
		os.remove(path)
		if not ok then error(err, 0) end
	end)

	helpers.it("(hotstrings-personal-only-apps) marks the leaf it reads, never an outdated one", function()
		local marked = {}
		local function mark(...) marked[#marked + 1] = table.concat({ ... }, ".") end
		LanguageSettings.mark_config_reads({ hotstrings = { personal_only_apps = { "code" } } }, mark)
		helpers.assert_eq(marked, { "hotstrings.personal_only_apps" })
		marked = {}
		LanguageSettings.mark_config_reads({ hotstrings = { personal_only_apps = "code" } }, mark)
		helpers.assert_eq(marked, {}, "a string is no list of applications")
	end)
end)

restore_family_preferences()
