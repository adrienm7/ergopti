--- tests/unit/settings/preferences/test_preferences_admission_mutation.lua

--- ==============================================================================
--- MODULE: Admission Of Stored Preferences
--- DESCRIPTION:
--- Which stored values reach the menu state. A value this build cannot use is
--- left out alone, with one warning naming it and its reason, and the rest of
--- config.toml still loads. Each rule is checked on both sides of its limit.
--- ==============================================================================

local helpers = require("tests.helpers")
local Fixture = require("tests.support.settings.preferences_mutation_fixture")

local URL_REASON = "the value is refused by its shared declaration (not_url)"

--- Single settings: the section, the leaf, the state key, the spellings that
--- load with the value they give, and the refused spellings with their reason.
local SETTINGS = {
	{ "hotstrings.dynamic.user_code", "enabled", "dynamichotstrings_user_code_enabled",
		{ ["true"] = true, ["false"] = false }, { ["1"] = "the programmable hotstring gate is not a boolean" } },
	{ "hotstrings.dynamic.user_code", "time_activation_seconds", "dynamichotstrings_user_code_time_activation_seconds",
		{ ["0"] = 0, ["2.5"] = 2.5 },
		{ ["-1"] = "the activation interval is not a finite non-negative number",
			['"2"'] = "the activation interval is not a finite non-negative number" } },
	{ "hotstrings", "idle_reset_seconds", "idle_reset_seconds", { ["0"] = 0, ["4.5"] = 4.5 },
		{ ["-1"] = "the idle reset is not a finite non-negative number of seconds",
			['"4"'] = "the idle reset is not a finite non-negative number of seconds" } },
	{ "hotstrings", "cascade_max_arrows", "cascade_max_arrows", { ["1"] = 1, ["10"] = 10 },
		{ ["0"] = "the cascade arrow count is not a whole number from 1 to 10",
			["11"] = "the cascade arrow count is not a whole number from 1 to 10",
			["2.5"] = "the cascade arrow count is not a whole number from 1 to 10" } },
	{ "hotstrings", "click_resets_word", "click_resets_word", { ["false"] = false, ["true"] = true },
		{ ["0"] = "the click reset is not a boolean" } },
	{ "hotstrings", "magic_key_space_enabled", "magic_key_space_enabled", { ["false"] = false, ["true"] = true },
		{ ["0"] = "the magic key space is not a boolean" } },
	{ "hotstrings", "quick_rates_daily", "quick_rates_daily", { ["false"] = false, ["true"] = true }, { ["0"] = "the daily update is not a boolean" } },
	{ "hotstrings", "quick_units", "quick_units", { ['"offer"'] = "offer", ['"off"'] = "off" },
		{ ["true"] = "quick_units is none of its choices" } },
	{ "hotstrings", "quick_currencies", "quick_currencies", { ['"offer"'] = "offer", ['"off"'] = "off" },
		{ ["true"] = "quick_currencies is none of its choices" } },
	{ "hotstrings", "quick_times", "quick_times", { ['"offer"'] = "offer", ['"off"'] = "off" },
		{ ["true"] = "quick_times is none of its choices" } },
	{ "hotstrings", "typed_sums", "typed_sums", { ['"offer"'] = "offer", ['"write"'] = "write", ['"off"'] = "off" },
		{ ["true"] = "typed_sums is none of its choices",
			['"on"'] = "typed_sums is none of its choices" } },
	{ "hotstrings", "backspace_restore_enabled", "backspace_restore_enabled", { ["false"] = false, ["true"] = true },
		{ ["0"] = "the Backspace restore is not a boolean" } },
	{ "hotstrings", "backspace_restore_window_ms", "backspace_restore_window_ms", { ["50"] = 50, ["10000"] = 10000 },
		{ ["49"] = "the Backspace restore window is outside its declared range of milliseconds",
			["10001"] = "the Backspace restore window is outside its declared range of milliseconds" } },
	{ "hotstrings", "arrow_resets_word", "arrow_resets_word", { ["false"] = false, ["true"] = true },
		{ ["0"] = "the arrow reset is not a boolean" } },
	{ "hotstrings", "shortcut_resets_word", "shortcut_resets_word", { ["false"] = false, ["true"] = true },
		{ ["0"] = "the shortcut reset is not a boolean" } },
	{ "hotstrings", "tap_hold_resets_word", "tap_hold_resets_word", { ["false"] = false, ["true"] = true },
		{ ["0"] = "the tap-hold reset is not a boolean" } },
	{ "hotstrings", "expansion_delay", "expansion_delay", { ["0.5"] = 0.5 },
		{ ['"slow"'] = "a number is expected here, not a string" } },
	{ "hotstrings", "typed_languages", "typed_languages", { ['["fr"]'] = { "fr" }, ["[]"] = {} }, {} },
	{ "hotstrings", "typed_languages_apps", "typed_languages_apps", { ["{}"] = {} },
		{ ["true"] = "a map is expected here, not a boolean" } },
	{ "hotstrings", "reminder_mode", "reminder_mode", { ['"Strict"'] = "strict", ['"off"'] = "off" },
		{ ['"loud"'] = "'loud' is no longer one of its values" } },
	{ "llm", "enabled", "llm_enabled", { ["true"] = true }, { ["1"] = "a boolean is expected here, not a number" } },
	{ "llm", "agent_mode", "llm_agent_mode", { ['"action"'] = "action", ['"Auto"'] = "auto" },
		{ ['"retired"'] = "'retired' is no longer an agent mode" } },
	{ "llm", "app_profile_overrides", "llm_app_profile_overrides", { ['""'] = "" },
		{ ['"x"'] = "the application profile overrides are unreadable (the stored value is not a v1 envelope)" } },
	{ "llm.trigger", "debounce_ms", "llm_debounce", { ["0"] = 0, ["250"] = 0.25, ["-1"] = -1 },
		{ ["-2"] = "the value is not a finite non-negative number",
			['"5"'] = "the value is not a finite non-negative number" } },
	{ "llm.trigger", "min_request_interval_ms", "llm_min_request_interval", { ["1500"] = 1.5 },
		{ ["-1"] = "the value is not a finite non-negative number" } },
	{ "llm.trigger", "while_hotstring_tooltip", "llm_while_hotstring_tooltip",
		{ ['"wait"'] = "wait", ['"both"'] = "both", ['"Both"'] = "both" },
		{ ['"never"'] = "'never' is not a choice for the AI prediction while a hotstring tooltip shows" } },
	{ "llm.generation", "temperature", "llm_temperature", { ["0"] = 0, ["1.3"] = 1.3 },
		{ ["1.4"] = "the value is refused by its shared declaration (above_maximum, 0..1.3)" } },
	{ "llm.generation", "min_words", "llm_min_words", { ["1"] = 1, ["20"] = 20 },
		{ ["0"] = "the value is refused by its shared declaration (below_minimum, 1..20)",
			["21"] = "the value is refused by its shared declaration (above_maximum, 1..20)" } },
	{ "llm.generation", "max_words", "llm_max_words", { ["0"] = 0, ["10000"] = 10000 },
		{ ["10001"] = "the value is refused by its shared declaration (above_maximum, 0..10000)" } },
	{ "llm.profiles", "num_predictions", "llm_num_predictions", { ["1"] = 1, ["10"] = 10 },
		{ ["11"] = "the value is refused by its shared declaration (above_maximum, 1..10)" } },
	{ "llm.display", "streaming", "llm_streaming", { ["false"] = false },
		{ ['"no"'] = "a boolean is expected here, not a string" } },
	{ "llm.navigation", "val_modifiers", "llm_val_modifiers", { ['["cmd","alt"]'] = { "cmd", "alt" }, ["[]"] = {} }, {} },
	{ "layout", "on_pause", "layout_on_pause", { ['"azerty"'] = "azerty", ['""'] = "" },
		{ ["false"] = "the layout to switch to is not a text value" } },
	{ "layout", "on_resume", "layout_on_resume", { ['"ergopti"'] = "ergopti", ['""'] = "" },
		{ ["false"] = "the layout to switch to is not a text value" } },
	{ "layout", "game_keys", "layout_game_keys", { ['"Letters"'] = "letters" },
		{ ['"arrows"'] = "'arrows' is no longer one of its values" } },
	{ "shortcuts", "chatgpt_url", "chatgpt_url", { ['""'] = "", ['"https://chat.example"'] = "https://chat.example" },
		{ ['"plain"'] = URL_REASON } },
	{ "shortcuts.caps_word", "idle_timeout_seconds", "caps_word_idle_timeout_seconds", { ["0"] = 0, ["3600"] = 3600 },
		{ ["-1"] = "the CapsWord delay is not a number of seconds in the declared range (0 = never)",
			["3601"] = "the CapsWord delay is not a number of seconds in the declared range (0 = never)" } },
	{ "shortcuts.caps_word", "terminators", "caps_word_terminators", { ['["space","tab"]'] = { "space", "tab" } },
		{ ['["space","space"]'] = "the CapsWord delimiters are not distinct catalogue keys (duplicate_terminator)" } },
	{ "ui", "menubar_icon", "menubar_icon", { ['"V2"'] = "v2" }, { ['"v9"'] = "'v9' is no longer one of its values" } },
	{ "updater", "channel", "update_channel", { ['"dev"'] = "dev", ["5"] = 5 }, {} },
}

helpers.describe("admission of one stored setting", function()
	for _, setting in ipairs(SETTINGS) do
		local section, leaf, key, accepted, refused = table.unpack(setting)
		helpers.it(section .. "." .. leaf, function()
			for spelling, value in pairs(accepted) do
				local values, reasons = Fixture.load("[" .. section .. "]\n" .. leaf .. " = " .. spelling .. "\n")
				helpers.assert_eq(values, { [key] = value }, spelling)
				helpers.assert_eq(reasons, {}, spelling)
			end
			for spelling, reason in pairs(refused) do
				local values, reasons = Fixture.load("[" .. section .. "]\n" .. leaf .. " = " .. spelling .. "\n")
				helpers.assert_eq(values, {}, spelling)
				helpers.assert_eq(reasons, { [section .. "." .. leaf] = reason }, spelling)
			end
		end)
	end

	helpers.it("refuses numbers no TOML spelling can hold when a decoded document carries them", function()
		Fixture.with(nil, function(preferences, run)
			for _, value in ipairs({ math.huge, 0 / 0 }) do
				run.lines[1] = nil
				require("settings.engine.migration.outdated").reset_for_tests()
				helpers.assert_eq(preferences.flatten_document({
					hotstrings = { dynamic = { user_code = { time_activation_seconds = value } } },
					llm = { trigger = { debounce_ms = value } },
				}), {})
				helpers.assert_eq(Fixture.outdated(run), {
					["hotstrings.dynamic.user_code.time_activation_seconds"] =
						"the activation interval is not a finite non-negative number",
					["llm.trigger.debounce_ms"] = "the value is not a finite non-negative number",
				})
				for index = #run.lines, 1, -1 do run.lines[index] = nil end
			end
		end)
	end)
end)

local PROFILES = require("ai.engine.settings.profile_registry_codec").encode({ { id = "mine", label = "Mine", raw_prompt = "x" } })

helpers.describe("admission of user prompt profiles", function()
	helpers.it("decodes the stored list, and leaves out an older or unreadable one", function()
		local values, reasons = Fixture.load('[llm]\nuser_profiles = "' .. PROFILES .. '"\n')
		helpers.assert_eq(values, { llm_user_profiles = { { id = "mine", label = "Mine", raw_prompt = "x" } } })
		helpers.assert_eq(reasons, {})
		for spelling, reason in pairs({
			['"older"'] = "an older build's list is stored here", ["3"] = "an older build's list is stored here",
			['"v2:AAAA"'] = "the stored list cannot be read", ['"v1:%%"'] = "the stored list cannot be read",
		}) do
			values, reasons = Fixture.load("[llm]\nuser_profiles = " .. spelling .. "\n")
			helpers.assert_eq(values, {}, spelling)
			helpers.assert_eq(reasons, { ["llm.user_profiles"] = reason }, spelling)
		end
	end)

	helpers.it("accepts an active profile that is built in, migrated or defined by the same file", function()
		for _, id in ipairs({ "basic", "advanced", "base_completion", "parallel" }) do
			local values, reasons = Fixture.load('[llm.profiles]\nactive = "' .. id .. '"\n')
			helpers.assert_eq(values, { llm_active_profile = id })
			helpers.assert_eq(reasons, {})
		end
		local source = '[llm]\nuser_profiles = "' .. PROFILES .. '"\n[llm.profiles]\nactive = "mine"\n'
		helpers.assert_eq(Fixture.load(source).llm_active_profile, "mine")
	end)

	helpers.it("reads past a stored profile without an id", function()
		local stored = require("ai.engine.settings.profile_registry_codec").encode({ { label = "nameless" }, { id = "mine" } })
		helpers.assert_eq(Fixture.load('[llm]\nuser_profiles = "' .. stored .. '"\n[llm.profiles]\nactive = "mine"\n').llm_active_profile, "mine")
	end)

	helpers.it("leaves out an active profile nothing defines any more", function()
		for _, stored in ipairs({ "", 'user_profiles = "older"\n', 'user_profiles = "v2:AAAA"\n', "user_profiles = 3\n" }) do
			local values, reasons = Fixture.load("[llm]\n" .. stored .. '[llm.profiles]\nactive = "mine"\n')
			helpers.assert_eq(values, {}, stored)
			helpers.assert_eq(reasons["llm.profiles.active"], "no built-in or user profile has this id", stored)
		end
	end)

	helpers.it("keeps only the profile shortcuts of a known profile, written as a table", function()
		local values, reasons = Fixture.load(table.concat({
			"[llm]", 'user_profiles = "' .. PROFILES .. '"', "[llm.profiles.shortcuts]",
			'mine = { mods = ["cmd"], key = "m" }', 'basic = { mods = [], key = "b" }',
			'parallel = { mods = [], key = "p" }', 'gone = { mods = [], key = "g" }', 'raw = "cmd+r"', "",
		}, "\n"))
		helpers.assert_eq(values.llm_profile_shortcuts, { mine = { mods = { "cmd" }, key = "m" }, basic = { mods = {}, key = "b" } })
		helpers.assert_eq(reasons, {
			["llm.profiles.shortcuts.gone"] = "no built-in or user profile has this id",
			["llm.profiles.shortcuts.parallel"] = "no built-in or user profile has this id",
			["llm.profiles.shortcuts.raw"] = "a profile shortcut is a table of mods and key",
		})
	end)

	helpers.it("keeps every reference while the shipped profiles cannot be read", function()
		for _, shipped in ipairs({ {}, "unreadable" }) do
			Fixture.with('[llm.profiles]\nactive = "gone"\n[llm.profiles.shortcuts]\ngone = "text"\n', function(preferences, run)
				local name = "ai.engine.settings.profile_selector"
				local real = package.loaded[name]
				package.loaded[name] = { load_built_in_profiles = function() return shipped end, load_legacy_ids = function() return {} end }
				local ok, values = pcall(preferences.load, run.path)
				package.loaded[name] = real
				helpers.assert_eq(ok, true, tostring(values))
				helpers.assert_eq(values, { llm_active_profile = "gone", llm_profile_shortcuts = { gone = "text" } })
				helpers.assert_eq(run.lines, {})
			end)
		end
	end)
end)

helpers.describe("admission of references to shipped profiles", function()
	helpers.it("takes ids only from well-formed shipped profiles, read once per document", function()
		Fixture.with('[llm.profiles]\nactive = "good"\n[llm.profiles.shortcuts]\ngood = {key = "g"}\n', function(preferences, run)
			local name, reads = "ai.engine.settings.profile_selector", 0
			local real = package.loaded[name]
			package.loaded[name] = {
				load_built_in_profiles = function() reads = reads + 1; return { "text", { label = "nameless" }, { id = 4 }, { id = "good" } } end,
				load_legacy_ids = function() return {} end,
			}
			local ok, values = pcall(preferences.load, run.path)
			package.loaded[name] = real
			helpers.assert_eq(ok, true, tostring(values))
			helpers.assert_eq(values, { llm_active_profile = "good", llm_profile_shortcuts = { good = { key = "g" } } })
			helpers.assert_eq(reads, 1)
		end)
	end)
end)

helpers.describe("admission of stored tables", function()
	helpers.it("reports a single value where a table of settings belongs, once for that table", function()
		local expected = "a table of settings is expected here"
		for source, path in pairs({ ["layout = 3\n"] = "layout", ["[llm]\nprofiles = 4\n"] = "llm.profiles",
			["[hotstrings]\ndynamic = 1\n"] = "hotstrings.dynamic", ["[hotstrings.dynamic]\nuser_code = 1\n"] = "hotstrings.dynamic.user_code",
			["[hotstrings]\ngroups = 4\n"] = "hotstrings.groups", ["[shortcuts]\nkeys = true\n"] = "shortcuts.keys" }) do
			local values, reasons = Fixture.load(source)
			helpers.assert_eq(values, {}, source)
			helpers.assert_eq(reasons, { [path] = expected }, source)
		end
	end)

	helpers.it("leaves what it does not know to other readers, without a report", function()
		local values, reasons = Fixture.load(table.concat({
			"[llm]", "future = 1", 'tap_3 = "none"', "later = [1]", "[llm.trigger]", "future = 3", "list = [1, 2]", "[llm.trigger.deep]", "x = 1",
			"[gestures.future]", "a = 1", "[other]", "enabled = true", "",
		}, "\n"))
		helpers.assert_eq({ values, reasons }, { {}, {} })
	end)

	helpers.it("keeps the shortcut switches this build declares", function()
		local declared = require("menu.engine.manifest_reader").declared_section_entries("shortcuts.keys")[1].id
		local values, reasons = Fixture.load("[shortcuts.keys]\n" .. declared .. " = true\nnot_declared = true\n")
		helpers.assert_eq(values, { shortcut_keys = { [declared] = true } })
		helpers.assert_eq(reasons, { ["shortcuts.keys.not_declared"] = "no setting of this build declares it" })
	end)

	helpers.it("reads the tables whose entries their own readers judge", function()
		local values, reasons = Fixture.load(table.concat({
			"[hotstrings]", 'delimiters = [{ key = "k" }]', "[metrics]", 'disabled_apps = ["com.a"]', "[llm]", 'agent_disabled_apps = ["com.b"]',
			"[shortcuts.personal]", "mine = false", "[llm.trigger]", 'disabled_apps = ["com.c"]', "",
		}, "\n"))
		helpers.assert_eq(values, { custom_delimiters = { { key = "k" } }, keystats_disabled_apps = { "com.a" }, llm_agent_disabled_apps = { "com.b" },
			personal_shortcuts = { mine = false }, llm_disabled_apps = { "com.c" } })
		helpers.assert_eq(reasons, {})
	end)

	helpers.it("keeps the well-formed saved models and names the others", function()
		local list = "a list of user model records is expected here"
		local values, reasons = Fixture.load('[[llm.models.user_models]]\nbackend = "mlx"\nname = "one"\n[[llm.models.user_models]]\nbackend = "mlx"\n')
		helpers.assert_eq(values, { llm_user_models = { { backend = "mlx", name = "one" } } })
		helpers.assert_eq(reasons, { ["llm.models.user_models.2"] = "a saved model record needs nonempty plain string backend and name fields" })
		values, reasons = Fixture.load("[llm.models]\nuser_models = 3\n")
		helpers.assert_eq({ values, reasons }, { {}, { ["llm.models.user_models"] = list } })
		values, reasons = Fixture.load("[llm.models.user_models]\na = 1\n")
		helpers.assert_eq({ values, reasons }, { { llm_user_models = {} }, { ["llm.models.user_models"] = list } })
	end)

	helpers.it("takes the wrap symbols from their own policy alone", function()
		local values, reasons = Fixture.load('[shortcuts.wrap_symbols]\nstates = { star = true, bad = "x" }\ncustom = [{ left = "ab", right = "c" }]\n')
		helpers.assert_eq(values, { wrap_symbol_states = { star = true } })
		helpers.assert_eq(reasons["shortcuts.wrap_symbols.custom"], "Custom Wrap symbols require an ordered pair array")
		for _, wrong in ipairs({ "custom = { a = 1 }", "states = [true]" }) do
			helpers.assert_eq(Fixture.load("[shortcuts.wrap_symbols]\n" .. wrong .. "\n"), {}, wrong)
		end
	end)

	helpers.it("keeps the gesture modes and sensitivities this build declares", function()
		local values, reasons = Fixture.load(table.concat({
			"[gestures.modes]", 'swipe_2_left = "Incremental"', 'swipe_2_right = "x9"', 'swipe_9 = "x1"',
			"[gestures.sensitivities]", 'swipe_2_left = "4.5"', "swipe_2_right = 60", "swipe_2_up = 61", "swipe_9 = 5", "",
		}, "\n"))
		helpers.assert_eq(values, { gesture_modes = { swipe_2_left = "incremental" },
			gesture_sensitivities = { swipe_2_left = "4.5", swipe_2_right = 60 } })
		helpers.assert_eq(reasons, {
			["gestures.modes.swipe_2_right"] = "'x9' is no longer one of its values",
			["gestures.modes.swipe_9"] = "no setting of this build declares it",
			["gestures.sensitivities.swipe_2_up"] = "the value is outside the supported sensitivity range",
			["gestures.sensitivities.swipe_9"] = "no setting of this build declares it",
		})
	end)
end)

helpers.describe("admission of stored switches and choices", function()
	helpers.it("splits the script-control switch from its slots and drops an unknown slot", function()
		local values, reasons = Fixture.load(table.concat({
			"[shortcuts.script_control]", "chords_enabled = false", 'script_altgr_escape = "none"',
			'script_altgr_enter = "any_action"', "script_altgr_delete = 3", 'script_altgr_f1 = "none"', "",
		}, "\n"))
		helpers.assert_eq(values, { script_control_enabled = false,
			script_control_shortcuts = { script_altgr_escape = "none", script_altgr_enter = "any_action" } })
		helpers.assert_eq(reasons, {
			["shortcuts.script_control.script_altgr_delete"] = "the value is not an action id",
			["shortcuts.script_control.script_altgr_f1"] = "no setting of this build declares it",
		})
	end)

	helpers.it("reads the CapsWord kinds beside its single settings", function()
		local values, reasons = Fixture.load(table.concat({
			"[shortcuts.caps_word]", "idle_timeout_seconds = 5", "[shortcuts.caps_word.pointer]", "gesture = false",
			"[shortcuts.caps_word.keys]", "deletion = true", "",
		}, "\n"))
		helpers.assert_eq(values, { caps_word_idle_timeout_seconds = 5, caps_word_pointer = { gesture = false },
			caps_word_keys = { deletion = true } })
		helpers.assert_eq(reasons, {})
	end)

	helpers.it("keeps terminator states of a built-in or defined delimiter, booleans only", function()
		local values, reasons = Fixture.load(table.concat({
			"[[hotstrings.terminators]]", 'key = "custom_1"', 'char = "!"', "[[hotstrings.terminators]]", "key = 4",
			"[hotstrings.terminator_states]", "space = false", "custom_1 = true", "gone = true", 'tab = "yes"',
			"[hotstrings.terminator_consume]", "space = true", "custom_1 = true", "tab = 1", "",
		}, "\n"))
		helpers.assert_eq(values.terminator_states, { space = false, custom_1 = true })
		helpers.assert_eq(values.terminator_consume, { space = true })
		helpers.assert_eq(reasons, {
			["hotstrings.terminator_states.gone"] = "no built-in or custom delimiter has this key",
			["hotstrings.terminator_states.tab"] = "the value is not a boolean",
			["hotstrings.terminator_consume.custom_1"] = "no built-in delimiter has this key",
			["hotstrings.terminator_consume.tab"] = "the value is not a boolean",
		})
		Fixture.with(nil, function(preferences)
			helpers.assert_eq(preferences.flatten_document({ hotstrings = { terminators = { "text", { char = "x" }, { key = "mine" } },
				terminator_states = { mine = true } } }).terminator_states, { mine = true })
		end)
		helpers.assert_eq(Fixture.load("[hotstrings]\nterminators = 3\n[hotstrings.terminator_states]\nspace = true\n").terminator_states,
			{ space = true })
	end)

	helpers.it("keeps hotstring choices that are booleans, by category and by section", function()
		local values, reasons = Fixture.load(table.concat({
			"[hotstrings.groups]", "rolls = false", 'magickey = "on"',
			"[hotstrings.modules]", "legacy = true", "list = [true]",
			"[hotstrings.modules.rolls]", "hc = false", "wh = 1", "",
		}, "\n"))
		helpers.assert_eq(values, { hotstrings = { rolls = false }, section_states = { rolls = { hc = false } } })
		helpers.assert_eq(reasons, {
			["hotstrings.groups.magickey"] = "a hotstring choice takes true or false",
			["hotstrings.modules.legacy"] = "section choices are not a table",
			["hotstrings.modules.list"] = "section choices are not a table",
			["hotstrings.modules.rolls.wh"] = "a hotstring choice takes true or false",
		})
	end)

	helpers.it("reads the personal-information switch from the section choices", function()
		local values, reasons = Fixture.load("[hotstrings.modules]\npersonal_info = true\n")
		helpers.assert_eq(values, { personal_info = true, section_states = {} })
		helpers.assert_eq(reasons, {})
	end)
end)

helpers.describe("admission of hotstring choices by name", function()
	helpers.it("judges categories and sections once the catalogue is published", function()
		Fixture.with(table.concat({
			"[hotstrings.groups]", "rolls = true", "gone = true",
			"[hotstrings.modules.rolls]", "hc = true", "gone = false", "[hotstrings.modules.gone]", "x = true", "",
		}, "\n"), function(preferences, run)
			package.loaded["hotstrings.engine.matcher.choice_catalogue"].publish(function(id)
				return id == "rolls" and { sections = { hc = true } } or nil
			end)
			local values = preferences.load(run.path)
			helpers.assert_eq(values, { hotstrings = { rolls = true }, section_states = { rolls = { hc = true } } })
			helpers.assert_eq(Fixture.outdated(run), {
				["hotstrings.groups.gone"] = "no loaded hotstring category has this id",
				["hotstrings.modules.gone"] = "no loaded hotstring category has this id",
				["hotstrings.modules.rolls.gone"] = "no loaded hotstring section has this name",
			})
		end)
	end)

	helpers.it("reports a section choice table stored under a key that is not a name", function()
		Fixture.with(nil, function(preferences, run)
			local values = preferences.flatten_document({ hotstrings = { modules = { [""] = { a = true }, rolls = { hc = true } } } })
			helpers.assert_eq(values, { section_states = { rolls = { hc = true } } })
			helpers.assert_eq(#run.lines, 1)
			helpers.assert_contains(run.lines[1].text, "not a text key")
			helpers.assert_contains(run.lines[1].text, "hotstrings.modules.")
		end)
	end)
end)

--- Loads a source while the gesture action catalogue is `catalogue`.
local function with_catalogue(source, catalogue)
	return Fixture.load(source, function() package.loaded["gestures.engine.actions"] = catalogue end)
end
local ACTIONS = "[gestures]\ntap_3 = \"kept\"\ntap_4 = \"gone\"\ntap_5 = \"none\"\nunknown_slot = \"kept\"\n"

local PARAMETERS = '[gestures.action_parameters]\ntap_3__open = "ok"\ntap_4__open = "bad"\nold__open = "ok"\nnoaction = "ok"\n'

--- A parameter catalogue with the real one's calls.
--- @param extra table|nil Replaced members.
local function parameters(extra)
	local catalogue = {
		split_action_parameter_key = function(key) return key:match("^(.-)__(.+)$") end,
		validate_action_parameter = function(action, value) return action == "open" and value == "ok" end,
		action_parameter_binding_fits = function(binding)
			if binding == "old" then return false, "retired here" end
			return nil
		end,
	}
	for key, value in pairs(extra or {}) do catalogue[key] = value ~= "absent" and value or nil end
	return catalogue
end

local DELAYS = "[hotstrings.delays]\nstar = 0.5\ntext = \"0.25\"\nbroken = \"fast\"\ngone = 1\n"

helpers.describe("admission through the loaded catalogues", function()
	helpers.it("leaves out a gesture action the catalogue no longer offers", function()
		local values, reasons = with_catalogue(ACTIONS, { is_assignable = function(action) return action == "kept" end })
		helpers.assert_eq(values, { gesture_actions = { tap_3 = "kept", tap_5 = "none" } })
		helpers.assert_eq(reasons, { ["gestures.tap_4"] = "action 'gone' no longer exists" })
	end)

	helpers.it("keeps every action while no catalogue can judge it", function()
		for _, catalogue in ipairs({ false, "text", {} }) do
			local values, reasons = with_catalogue(ACTIONS, catalogue or nil)
			helpers.assert_eq(values, { gesture_actions = { tap_3 = "kept", tap_4 = "gone", tap_5 = "none" } })
			helpers.assert_eq(reasons, {})
		end
	end)

	helpers.it("treats an answer other than true as retired, and text as the only action id", function()
		Fixture.with(nil, function(preferences)
			package.loaded["gestures.engine.actions"] = { is_assignable = function() return "yes" end }
			helpers.assert_eq({ preferences.action_is_retired("a") }, { true, "action 'a' no longer exists" })
			helpers.assert_eq(preferences.action_is_retired("none"), false)
			helpers.assert_eq({ preferences.action_is_retired(7) }, { true, "the value is not an action id" })
			package.loaded["gestures.engine.actions"] = { is_assignable = function() return true end }
			helpers.assert_eq(preferences.action_is_retired("a"), false)
			helpers.assert_eq({ preferences.action_is_retired(nil) }, { true, "the value is not an action id" })
		end)
	end)

	helpers.it("judges an action parameter by its name, its binding and its value", function()
		local values, reasons = with_catalogue(PARAMETERS, parameters())
		helpers.assert_eq(values, { gesture_action_parameters = { tap_3__open = "ok" } })
		helpers.assert_eq(reasons, {
			["gestures.action_parameters.tap_4__open"] = "the value no longer fits its action's parameter",
			["gestures.action_parameters.old__open"] = "retired here",
			["gestures.action_parameters.noaction"] = "no action parameter of this build has this name",
		})
	end)

	helpers.it("names a retired gesture when the binding owner gives no reason", function()
		local _, reasons = with_catalogue(PARAMETERS, parameters({ action_parameter_binding_fits = function() return false end }))
		helpers.assert_eq(reasons["gestures.action_parameters.tap_3__open"], "no gesture slot of this build has this name")
	end)

	helpers.it("keeps a parameter whose judge is missing or raises", function()
		local all = { tap_3__open = "ok", tap_4__open = "bad", old__open = "ok", noaction = "ok" }
		for _, catalogue in ipairs({ "text", parameters({ split_action_parameter_key = "absent" }),
			parameters({ validate_action_parameter = "absent" }) }) do
			helpers.assert_eq(with_catalogue(PARAMETERS, catalogue), { gesture_action_parameters = all })
		end
		helpers.assert_eq(with_catalogue(PARAMETERS, nil), { gesture_action_parameters = all })
		helpers.assert_eq(with_catalogue(PARAMETERS, parameters({ action_parameter_binding_fits = "absent" })),
			{ gesture_action_parameters = { tap_3__open = "ok", old__open = "ok" } })
		helpers.assert_eq(with_catalogue(PARAMETERS, parameters({ validate_action_parameter = function() error("no judge") end })),
			{ gesture_action_parameters = { tap_3__open = "ok", tap_4__open = "bad" } })
	end)

	helpers.it("judges a hotstring delay by the engine's declared delays", function()
		local values, reasons = Fixture.load(DELAYS, function()
			package.loaded["hotstrings.engine.expander"] = { DELAYS_DEFAULT = { star = 1, text = 1, broken = 1 } }
		end)
		helpers.assert_eq(values, { delays = { star = 0.5, text = "0.25" } })
		helpers.assert_eq(reasons, {
			["hotstrings.delays.broken"] = "the value is not a number of seconds",
			["hotstrings.delays.gone"] = "no hotstring delay of this build has this name",
		})
	end)

	helpers.it("keeps every hotstring delay before the engine declares its own", function()
		for _, engine in ipairs({ false, "text", {} }) do
			local values, reasons = Fixture.load(DELAYS, function() package.loaded["hotstrings.engine.expander"] = engine or nil end)
			helpers.assert_eq(values, { delays = { star = 0.5, text = "0.25", broken = "fast", gone = 1 } })
			helpers.assert_eq(reasons, {})
		end
	end)
end)
